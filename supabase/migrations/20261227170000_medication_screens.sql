-- Functions used by the medication screens.

-- A retried operation must be the same operation. If the quantity differs, the
-- first attempt was already saved and the user has to look at the stock again.
create or replace function public.record_stock_event(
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
      and kind = p_kind and quantity = p_quantity
  ) then
    raise exception 'operation_id_conflict' using errcode = '22023';
  end if;
end $$;

create function private.assert_schedule_entries(p_entries jsonb) returns void
language plpgsql immutable set search_path = '' as $$
begin
  if p_entries is null or jsonb_typeof(p_entries) <> 'array' or jsonb_array_length(p_entries) = 0 then
    raise exception 'schedule_required' using errcode = '22023';
  end if;
end $$;

-- Saves the medication, its schedule and the first count together, or nothing.
-- The client picks p_id once, so a retry does not add the medication twice.
create function public.create_medication(
  p_id uuid, p_care_recipient_id uuid, p_details jsonb, p_entries jsonb default null,
  p_initial_quantity numeric default null)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_as_needed boolean := coalesce((p_details ->> 'is_as_needed')::boolean, false);
begin
  if not exists (select 1 from private.my_recipient_ids() r where r = p_care_recipient_id) then
    raise exception 'recipient_not_found' using errcode = '42501';
  end if;
  insert into public.medications (id, care_recipient_id, name, strength, unit, instructions,
                                  end_date, warning_days, is_as_needed, created_by)
  values (p_id, p_care_recipient_id, btrim(p_details ->> 'name'), p_details ->> 'strength',
          coalesce(p_details ->> 'unit', 'tabl.'), p_details ->> 'instructions',
          (p_details ->> 'end_date')::date, coalesce((p_details ->> 'warning_days')::integer, 7),
          v_as_needed, (select auth.uid()))
  on conflict (id) do nothing;
  if not found then
    perform private.assert_medication_access(p_id);
    return;
  end if;

  if not v_as_needed then
    perform private.assert_schedule_entries(p_entries);
    perform public.set_medication_schedule(p_id, p_entries);
  end if;
  if p_initial_quantity is not null then
    perform public.record_stock_event(p_id, 'count', p_initial_quantity, p_id);
  end if;
end $$;

-- p_entries null leaves the schedule as it is. By default a new schedule starts
-- tomorrow, so changing an hour does not add a second dose today.
create function public.update_medication(
  p_medication_id uuid, p_details jsonb, p_entries jsonb default null,
  p_from_tomorrow boolean default true)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_from timestamptz;
begin
  perform private.assert_medication_access(p_medication_id);
  update public.medications
     set name = btrim(p_details ->> 'name'), strength = p_details ->> 'strength',
         unit = coalesce(p_details ->> 'unit', unit), instructions = p_details ->> 'instructions',
         end_date = (p_details ->> 'end_date')::date,
         warning_days = coalesce((p_details ->> 'warning_days')::integer, warning_days)
   where id = p_medication_id;
  if p_entries is not null then
    perform private.assert_schedule_entries(p_entries);
    if p_from_tomorrow then
      select ((now() at time zone r.timezone)::date + 1)::timestamp at time zone r.timezone into v_from
      from public.medications m join public.care_recipients r on r.id = m.care_recipient_id
      where m.id = p_medication_id;
    end if;
    perform public.set_medication_schedule(p_medication_id, p_entries, v_from);
  end if;
end $$;

-- "Today" is today where the person lives, not where the phone is.
create function public.get_todays_doses(p_care_recipient_id uuid)
returns table (medication_id uuid, medication_name text, medication_strength text, unit text,
               schedule_id uuid, local_date date, local_time text, quantity numeric,
               status text, can_mark_taken boolean)
language sql stable security definer set search_path = '' as $$
  select m.id, m.name, m.strength, m.unit, d.schedule_id, d.local_date,
         to_char(d.planned_at at time zone r.timezone, 'HH24:MI'), d.quantity, i.status,
         d.planned_at <= now() + interval '12 hours'
  from public.medications m
  join public.care_recipients r on r.id = m.care_recipient_id
  cross join lateral (select (now() at time zone r.timezone)::date as day) t
  cross join lateral private.scheduled_doses(
    m.id, (t.day::timestamp at time zone r.timezone) - interval '1 second',
    (t.day + 1)::timestamp at time zone r.timezone) d
  left join public.medication_intakes i
    on i.schedule_id = d.schedule_id and i.local_date = d.local_date
  where m.care_recipient_id = p_care_recipient_id
    and m.care_recipient_id in (select private.my_recipient_ids())
    and d.local_date = t.day
  order by d.planned_at, m.name
$$;

-- When the box is counted close to a dose, only the user knows whether that dose
-- is still inside. Returns the dose to ask about, if any.
create function public.get_dose_to_confirm(p_medication_id uuid)
returns table (planned_at timestamptz, local_time text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.assert_medication_access(p_medication_id);
  return query
  select d.planned_at, to_char(d.planned_at at time zone r.timezone, 'HH24:MI')
  from public.medications m
  join public.care_recipients r on r.id = m.care_recipient_id
  cross join lateral private.scheduled_doses(
    m.id, now() - interval '3 hours', now() + interval '3 hours') d
  left join public.medication_intakes i
    on i.schedule_id = d.schedule_id and i.local_date = d.local_date
  where m.id = p_medication_id and i.id is null
  order by abs(extract(epoch from d.planned_at - now())) limit 1;
end $$;

create function public.record_stock_count(
  p_medication_id uuid, p_quantity numeric, p_operation_id uuid,
  p_dose_at timestamptz default null, p_dose_taken boolean default null)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.record_stock_event(p_medication_id, 'count', p_quantity, p_operation_id,
    case when p_dose_at is null or p_dose_taken is null then now()
         when p_dose_taken then greatest(now(), p_dose_at)
         else least(now(), p_dose_at - interval '1 second') end);
end $$;

revoke all on function
  private.assert_schedule_entries(jsonb),
  public.create_medication(uuid, uuid, jsonb, jsonb, numeric),
  public.update_medication(uuid, jsonb, jsonb, boolean),
  public.get_todays_doses(uuid),
  public.get_dose_to_confirm(uuid),
  public.record_stock_count(uuid, numeric, uuid, timestamptz, boolean)
from public, anon, authenticated;
grant execute on function
  public.create_medication(uuid, uuid, jsonb, jsonb, numeric),
  public.update_medication(uuid, jsonb, jsonb, boolean),
  public.get_todays_doses(uuid),
  public.get_dose_to_confirm(uuid),
  public.record_stock_count(uuid, numeric, uuid, timestamptz, boolean)
to authenticated;
