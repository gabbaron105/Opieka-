-- The only place where medication stock is calculated.
--
-- stock = last count + later purchases - later scheduled doses (unless skipped)
--         - later as-needed doses, never below zero.
-- Marking a scheduled dose as taken only confirms it; it is never subtracted again.

create function private.assert_medication_access(p_medication_id uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (
    select 1 from public.medications
    where id = p_medication_id and care_recipient_id in (select private.my_recipient_ids())
  ) then
    raise exception 'medication_not_found' using errcode = '42501';
  end if;
end $$;

-- Doses planned in (p_from, p_to]. Wall-clock times are resolved in the person's
-- time zone, one dose per schedule and local date, also across DST changes.
create function private.scheduled_doses(p_medication_id uuid, p_from timestamptz, p_to timestamptz)
returns table (schedule_id uuid, local_date date, planned_at timestamptz, quantity numeric)
language sql stable security definer set search_path = '' as $$
  select s.id, d.day, p.planned_at, s.dose_quantity
  from public.medications m
  join public.care_recipients r on r.id = m.care_recipient_id
  join public.medication_schedules s on s.medication_id = m.id
  cross join lateral (
    select g::date as day
    from generate_series(
      ((p_from at time zone r.timezone)::date - 1)::timestamp,
      ((p_to at time zone r.timezone)::date + 1)::timestamp,
      interval '1 day') g
  ) d
  cross join lateral (
    select (d.day + s.time_of_day) at time zone r.timezone as planned_at
  ) p
  where m.id = p_medication_id
    and extract(isodow from d.day)::smallint = any (s.days_of_week)
    and (m.start_date is null or d.day >= m.start_date)
    and (m.end_date is null or d.day <= m.end_date)
    and p.planned_at > p_from and p.planned_at <= p_to
    and p.planned_at >= s.valid_from
    and (s.valid_to is null or p.planned_at < s.valid_to)
$$;

-- Scheduled doses to subtract. A dose already marked before the baseline was
-- physically gone when the stock was counted, so it is left out.
create function private.consumed_quantity(
  p_medication_id uuid, p_from timestamptz, p_to timestamptz, p_baseline_at timestamptz)
returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(d.quantity), 0)
  from private.scheduled_doses(p_medication_id, p_from, p_to) d
  left join public.medication_intakes i
    on i.schedule_id = d.schedule_id and i.local_date = d.local_date
  where i.id is null or (i.status = 'taken' and i.marked_at > p_baseline_at)
$$;

create function private.medication_stock_at(p_medication_id uuid, p_at timestamptz)
returns table (
  quantity numeric,               -- null when nothing was ever entered
  first_missing_dose_at timestamptz,
  runs_out_on date,               -- local date of the first dose that cannot be covered
  days_left integer,
  status text                     -- inactive | as_needed | unknown | no_schedule | ok | low | out
)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_med record;
  v_base record;
  v_event record;
  v_missing record;
  v_balance numeric;
  v_cursor timestamptz;
  v_has_doses boolean;
begin
  select m.is_active, m.is_as_needed, m.warning_days, r.timezone into v_med
  from public.medications m join public.care_recipients r on r.id = m.care_recipient_id
  where m.id = p_medication_id;
  if not found then return; end if;

  select e.id, e.quantity, e.occurred_at, e.doses_cutoff_at into v_base
  from public.medication_stock_events e
  where e.medication_id = p_medication_id and e.kind = 'count' and e.occurred_at <= p_at
  order by e.occurred_at desc, e.id desc limit 1;

  if not found then
    -- Without a count, start from an empty box right before the first event.
    select e.id - 1 as id, 0::numeric as quantity, e.occurred_at,
           e.occurred_at as doses_cutoff_at into v_base
    from public.medication_stock_events e
    where e.medication_id = p_medication_id and e.occurred_at <= p_at
    order by e.occurred_at, e.id limit 1;
  end if;

  if v_base.id is not null then
    v_balance := v_base.quantity;
    v_cursor := v_base.doses_cutoff_at;

    -- Go event by event: an empty box stays at zero, it never builds up a debt
    -- that would eat into the next purchase.
    for v_event in
      select x.happened_at, x.delta from (
        select e.occurred_at as happened_at, e.id as seq, e.quantity as delta
        from public.medication_stock_events e
        where e.medication_id = p_medication_id and e.kind <> 'count'
          and e.occurred_at <= p_at
          and (e.occurred_at, e.id) > (v_base.occurred_at, v_base.id)
        union all
        select i.taken_at, 9223372036854775807, -i.quantity
        from public.medication_intakes i
        where i.medication_id = p_medication_id and i.schedule_id is null
          and i.taken_at > v_base.occurred_at and i.taken_at <= p_at
      ) x order by x.happened_at, x.seq
    loop
      if v_event.happened_at > v_cursor then
        v_balance := greatest(0, v_balance - private.consumed_quantity(
          p_medication_id, v_cursor, v_event.happened_at, v_base.occurred_at));
        v_cursor := v_event.happened_at;
      end if;
      v_balance := greatest(0, v_balance + v_event.delta);
    end loop;

    if p_at > v_cursor then
      v_balance := greatest(0, v_balance - private.consumed_quantity(
        p_medication_id, v_cursor, p_at, v_base.occurred_at));
      v_cursor := p_at;
    end if;
  end if;

  quantity := v_balance;

  if not v_med.is_active then status := 'inactive'; return next; return; end if;
  if v_med.is_as_needed then status := 'as_needed'; return next; return; end if;
  if v_balance is null then status := 'unknown'; return next; return; end if;

  select exists (select 1 from private.scheduled_doses(
    p_medication_id, v_cursor, p_at + interval '14 days')) into v_has_doses;

  select f.local_date, f.planned_at, f.n into v_missing
  from (
    select d.local_date, d.planned_at,
           sum(d.quantity) over w as needed, row_number() over w as n
    from private.scheduled_doses(p_medication_id, v_cursor, p_at + interval '2 years') d
    left join public.medication_intakes i
      on i.schedule_id = d.schedule_id and i.local_date = d.local_date
    where i.id is null or (i.status = 'taken' and i.marked_at > v_base.occurred_at)
    window w as (order by d.planned_at, d.schedule_id)
  ) f
  where f.needed > v_balance
  order by f.n limit 1;

  if v_missing.planned_at is null then
    status := case when v_has_doses then 'ok' else 'no_schedule' end;
  else
    first_missing_dose_at := v_missing.planned_at;
    runs_out_on := v_missing.local_date;
    days_left := v_missing.local_date - (p_at at time zone v_med.timezone)::date;
    status := case when v_missing.n = 1 then 'out'
                   when days_left <= v_med.warning_days then 'low'
                   else 'ok' end;
  end if;
  return next;
end $$;

create function public.get_medication_stock(p_care_recipient_id uuid)
returns table (medication_id uuid, quantity numeric, first_missing_dose_at timestamptz,
               runs_out_on date, days_left integer, status text)
language sql stable security definer set search_path = '' as $$
  select m.id, s.quantity, s.first_missing_dose_at, s.runs_out_on, s.days_left, s.status
  from public.medications m
  cross join lateral private.medication_stock_at(m.id, now()) s
  where m.care_recipient_id = p_care_recipient_id
    and m.care_recipient_id in (select private.my_recipient_ids())
$$;

-- p_entries: [{"time": "08:00", "days": [1,2,3], "quantity": 0.5}, ...]
-- Replaces the whole schedule from p_effective_from (default: now).
create function public.set_medication_schedule(
  p_medication_id uuid, p_entries jsonb, p_effective_from timestamptz default null)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_from timestamptz := greatest(coalesce(p_effective_from, now()), now());
  v_med record;
begin
  perform private.assert_medication_access(p_medication_id);
  select is_as_needed, is_active into v_med
  from public.medications where id = p_medication_id for update;
  if v_med.is_as_needed or not v_med.is_active then
    raise exception 'schedule_not_allowed' using errcode = '22023';
  end if;
  if jsonb_typeof(p_entries) <> 'array' or jsonb_array_length(p_entries) > 24 then
    raise exception 'invalid_schedule' using errcode = '22023';
  end if;

  update public.medication_schedules
     set valid_to = greatest(valid_from, v_from)
   where medication_id = p_medication_id and (valid_to is null or valid_to > v_from);

  insert into public.medication_schedules
    (medication_id, time_of_day, days_of_week, dose_quantity, valid_from)
  select p_medication_id, (e ->> 'time')::time,
         case when e ? 'days'
              then array(select distinct x::smallint from jsonb_array_elements_text(e -> 'days') x)
              else '{1,2,3,4,5,6,7}'::smallint[] end,
         (e ->> 'quantity')::numeric, v_from
  from jsonb_array_elements(p_entries) e;
end $$;

-- Safe to retry with the same p_operation_id: it is stored once.
create function public.record_stock_event(
  p_medication_id uuid, p_kind text, p_quantity numeric, p_operation_id uuid,
  p_doses_cutoff_at timestamptz default null, p_note text default null)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.assert_medication_access(p_medication_id);
  insert into public.medication_stock_events
    (medication_id, kind, quantity, doses_cutoff_at, operation_id, note, created_by)
  values (p_medication_id, p_kind, p_quantity,
          case when p_kind = 'count' then coalesce(p_doses_cutoff_at, now()) end,
          p_operation_id, p_note, (select auth.uid()))
  on conflict (operation_id) do nothing;
  if not found and not exists (
    select 1 from public.medication_stock_events
    where operation_id = p_operation_id and medication_id = p_medication_id
  ) then
    raise exception 'operation_id_conflict' using errcode = '22023';
  end if;
end $$;

-- p_status: taken | skipped | null (removes the mark)
create function public.mark_scheduled_dose(p_schedule_id uuid, p_local_date date, p_status text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_medication_id uuid;
  v_planned_at timestamptz;
begin
  select medication_id into v_medication_id
  from public.medication_schedules where id = p_schedule_id;
  perform private.assert_medication_access(v_medication_id);

  if p_status is null then
    delete from public.medication_intakes
    where schedule_id = p_schedule_id and local_date = p_local_date;
    return;
  end if;

  select d.planned_at into v_planned_at
  from private.scheduled_doses(v_medication_id,
    p_local_date::timestamptz - interval '2 days', p_local_date::timestamptz + interval '3 days') d
  where d.schedule_id = p_schedule_id and d.local_date = p_local_date;
  if v_planned_at is null then
    raise exception 'dose_not_planned' using errcode = '22023';
  end if;
  if p_status = 'taken' and v_planned_at > now() + interval '12 hours' then
    raise exception 'dose_too_far_ahead' using errcode = '22023';
  end if;

  -- Repeating the same mark keeps marked_at, which the stock calculation relies on.
  insert into public.medication_intakes as i
    (medication_id, schedule_id, local_date, planned_at, status, marked_by)
  values (v_medication_id, p_schedule_id, p_local_date, v_planned_at, p_status, (select auth.uid()))
  on conflict (schedule_id, local_date) do update
    set status = excluded.status, marked_at = now(), marked_by = excluded.marked_by
    where i.status <> excluded.status;
end $$;

create function public.record_as_needed_intake(
  p_medication_id uuid, p_quantity numeric, p_operation_id uuid,
  p_taken_at timestamptz default null)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.assert_medication_access(p_medication_id);
  if not (select is_as_needed from public.medications where id = p_medication_id) then
    raise exception 'medication_is_scheduled' using errcode = '22023';
  end if;
  if p_taken_at > now() then
    raise exception 'taken_in_future' using errcode = '22023';
  end if;
  insert into public.medication_intakes
    (medication_id, status, quantity, taken_at, marked_by, operation_id)
  values (p_medication_id, 'taken', p_quantity, coalesce(p_taken_at, now()),
          (select auth.uid()), p_operation_id)
  on conflict (operation_id) do nothing;
  if not found and not exists (
    select 1 from public.medication_intakes
    where operation_id = p_operation_id and medication_id = p_medication_id
  ) then
    raise exception 'operation_id_conflict' using errcode = '22023';
  end if;
end $$;

revoke all on function
  private.assert_medication_access(uuid),
  private.scheduled_doses(uuid, timestamptz, timestamptz),
  private.consumed_quantity(uuid, timestamptz, timestamptz, timestamptz),
  private.medication_stock_at(uuid, timestamptz),
  public.get_medication_stock(uuid),
  public.set_medication_schedule(uuid, jsonb, timestamptz),
  public.record_stock_event(uuid, text, numeric, uuid, timestamptz, text),
  public.mark_scheduled_dose(uuid, date, text),
  public.record_as_needed_intake(uuid, numeric, uuid, timestamptz)
from public, anon, authenticated;

grant execute on function
  public.get_medication_stock(uuid),
  public.set_medication_schedule(uuid, jsonb, timestamptz),
  public.record_stock_event(uuid, text, numeric, uuid, timestamptz, text),
  public.mark_scheduled_dose(uuid, date, text),
  public.record_as_needed_intake(uuid, numeric, uuid, timestamptz)
to authenticated;
