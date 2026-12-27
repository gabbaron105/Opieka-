-- Doses for reminders set on the phone. The phone never works out hours itself.
-- Starts 12 hours back, so a reminder still on screen can be cleared once somebody
-- else has marked the dose.
create function public.get_reminder_doses(p_days integer default 30)
returns table (care_recipient_id uuid, recipient_name text, medication_name text,
               medication_strength text, unit text, schedule_id uuid, local_date date,
               local_time text, planned_at timestamptz, quantity numeric, status text)
language sql stable security definer set search_path = '' as $$
  select r.id, r.full_name, m.name, m.strength, m.unit, d.schedule_id, d.local_date,
         to_char(d.planned_at at time zone r.timezone, 'HH24:MI'), d.planned_at, d.quantity, i.status
  from public.medications m
  join public.care_recipients r on r.id = m.care_recipient_id
  cross join lateral private.scheduled_doses(
    m.id, now() - interval '12 hours', now() + make_interval(days => least(greatest(p_days, 1), 60))) d
  left join public.medication_intakes i
    on i.schedule_id = d.schedule_id and i.local_date = d.local_date
  where m.is_active and m.care_recipient_id in (select private.my_recipient_ids())
  order by d.planned_at, r.id, m.name
$$;

revoke all on function public.get_reminder_doses(integer) from public, anon, authenticated;
grant execute on function public.get_reminder_doses(integer) to authenticated;
