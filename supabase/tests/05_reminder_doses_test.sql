begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select no_plan();

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'a@pgtap.local'),
  ('00000000-0000-0000-0000-0000000000b1', 'b@pgtap.local');
insert into care_recipients (id, family_id, full_name)
select '10000000-0000-0000-0000-0000000000a1', family_id, 'Mama' from family_members
where user_id = '00000000-0000-0000-0000-0000000000a1';
insert into medications (id, care_recipient_id, name) values
  ('20000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1', 'Lek'),
  ('20000000-0000-0000-0000-0000000000a2', '10000000-0000-0000-0000-0000000000a1', 'Zakonczony');
insert into medication_schedules (id, medication_id, time_of_day, dose_quantity, valid_from)
select ('30000000-0000-0000-0000-0000000000a' || n)::uuid, ('20000000-0000-0000-0000-0000000000a' || n)::uuid,
       ((now() + interval '1 hour') at time zone 'Europe/Warsaw')::time, 0.5, now() - interval '3 days'
from generate_series(1, 2) n;
update medications set is_active = false where id = '20000000-0000-0000-0000-0000000000a2';

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select is((select count(*) from get_reminder_doses(3)), 3::bigint, 'one dose a day, stopped medication left out');
select is((select count(*) from get_reminder_doses(3) where planned_at < now() - interval '12 hours'), 0::bigint, 'nothing older than 12 hours');
select is((select min(recipient_name || local_time) from get_reminder_doses(1)),
  'Mama' || to_char((now() + interval '1 hour') at time zone 'Europe/Warsaw', 'HH24:MI'), 'local time of the person');
select mark_scheduled_dose(schedule_id, local_date, 'taken') from get_reminder_doses(1);
select is((select status from get_reminder_doses(1)), 'taken', 'a marked dose says so');
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select is_empty($$select * from get_reminder_doses(30)$$, 'stranger gets nothing');
set local role anon;
select throws_ok($$select * from get_reminder_doses(30)$$, '42501', null, 'signed out gets nothing');

reset role;
select * from finish();
rollback;
