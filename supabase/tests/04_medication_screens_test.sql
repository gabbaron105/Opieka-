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

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';

-- Adding: everything or nothing, and safe to retry
select lives_ok($$select create_medication('20000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1',
  '{"name":" Lek ","unit":"tabl.","warning_days":5}', '[{"time":"00:00","quantity":0.5},{"time":"23:59","quantity":1}]', 30)$$, 'medication added');
select lives_ok($$select create_medication('20000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1',
  '{"name":"Lek"}', '[{"time":"08:00","quantity":1}]', 30)$$, 'retry accepted');
select is((select count(*) from medication_schedules where medication_id = '20000000-0000-0000-0000-0000000000a1'), 2::bigint, 'retry changed nothing');
select is((select name || warning_days from medications where id = '20000000-0000-0000-0000-0000000000a1'), 'Lek5', 'details saved');
select throws_ok($$select create_medication('20000000-0000-0000-0000-0000000000a2', '10000000-0000-0000-0000-0000000000a1',
  '{"name":"Bez godzin"}', '[]', 30)$$, '22023', 'schedule_required', 'regular medication needs a schedule');
select throws_ok($$select create_medication('20000000-0000-0000-0000-0000000000a2', '10000000-0000-0000-0000-0000000000a1',
  '{"name":"Zla dawka"}', '[{"time":"08:00","quantity":0}]', 30)$$, '23514', null, 'dose must be positive');
select is((select count(*) from medications where id = '20000000-0000-0000-0000-0000000000a2'), 0::bigint, 'nothing is left after a failure');
select lives_ok($$select create_medication('20000000-0000-0000-0000-0000000000a3', '10000000-0000-0000-0000-0000000000a1',
  '{"name":"Dorazny","is_as_needed":true}', null, 10)$$, 'as-needed needs no schedule');
select is((select status || quantity::float from get_medication_stock('10000000-0000-0000-0000-0000000000a1')
  where medication_id = '20000000-0000-0000-0000-0000000000a3'), 'as_needed10', 'with its first count');

-- Same operation id with another quantity is reported instead of ignored
select record_stock_event('20000000-0000-0000-0000-0000000000a3', 'purchase', 20, '40000000-0000-0000-0000-0000000000a1');
select throws_ok($$select record_stock_event('20000000-0000-0000-0000-0000000000a3', 'purchase', 30, '40000000-0000-0000-0000-0000000000a1')$$,
  '22023', 'operation_id_conflict', 'changed retry is reported');

-- Today
select is((select array_agg(local_time) from get_todays_doses('10000000-0000-0000-0000-0000000000a1')), array['23:59'], 'today has only the dose after adding');
select mark_scheduled_dose(schedule_id, local_date, 'skipped') from get_todays_doses('10000000-0000-0000-0000-0000000000a1');
select is((select status from get_todays_doses('10000000-0000-0000-0000-0000000000a1')), 'skipped', 'mark is shown');

-- Editing: by default the new schedule starts tomorrow
select lives_ok($$select update_medication('20000000-0000-0000-0000-0000000000a1', '{"name":"Lek 2","unit":"tabl."}', '[{"time":"23:58","quantity":2}]')$$, 'edited');
select is((select array_agg(local_time) from get_todays_doses('10000000-0000-0000-0000-0000000000a1')), array['23:59'], 'today is unchanged');
select is((select count(*) from medication_schedules where medication_id = '20000000-0000-0000-0000-0000000000a1' and valid_to is null
  and valid_from = ((now() at time zone 'Europe/Warsaw')::date + 1)::timestamp at time zone 'Europe/Warsaw'), 1::bigint, 'new version starts at local midnight');
select lives_ok($$select update_medication('20000000-0000-0000-0000-0000000000a1', '{"name":"Lek 3"}')$$, 'details only');
select is((select count(*) from medication_schedules where medication_id = '20000000-0000-0000-0000-0000000000a1' and valid_to is null), 1::bigint, 'schedule untouched');
reset role;

-- Counting close to a dose: one dose 30 minutes ago and one in an hour
insert into medications (id, care_recipient_id, name) values
  ('20000000-0000-0000-0000-0000000000a4', '10000000-0000-0000-0000-0000000000a1', 'Przed chwila'),
  ('20000000-0000-0000-0000-0000000000a5', '10000000-0000-0000-0000-0000000000a1', 'Za chwile');
insert into medication_schedules (medication_id, time_of_day, dose_quantity, valid_from) values
  ('20000000-0000-0000-0000-0000000000a4', ((now() - interval '30 minutes') at time zone 'Europe/Warsaw')::time, 1, now() - interval '2 hours'),
  ('20000000-0000-0000-0000-0000000000a5', ((now() + interval '1 hour') at time zone 'Europe/Warsaw')::time, 1, now() - interval '2 hours');
set local role authenticated;
select is((select count(*) from get_dose_to_confirm('20000000-0000-0000-0000-0000000000a4')), 1::bigint, 'asks about the recent dose');
select record_stock_count('20000000-0000-0000-0000-0000000000a4', 10, gen_random_uuid(), planned_at, false) from get_dose_to_confirm('20000000-0000-0000-0000-0000000000a4');
select record_stock_count('20000000-0000-0000-0000-0000000000a5', 10, gen_random_uuid(), planned_at, true) from get_dose_to_confirm('20000000-0000-0000-0000-0000000000a5');
reset role;
select is((select quantity from private.medication_stock_at('20000000-0000-0000-0000-0000000000a4', now())), 9::numeric, 'not taken yet: still to be subtracted');
select is((select quantity from private.medication_stock_at('20000000-0000-0000-0000-0000000000a5', now() + interval '2 hours')), 10::numeric, 'taken early: not subtracted later');

-- Marked as taken early, then counted: the count already lacks that dose
insert into medications (id, care_recipient_id, name) values
  ('20000000-0000-0000-0000-0000000000a6', '10000000-0000-0000-0000-0000000000a1', 'Wziety wczesniej');
insert into medication_schedules (id, medication_id, time_of_day, dose_quantity, valid_from) values
  ('30000000-0000-0000-0000-0000000000a6', '20000000-0000-0000-0000-0000000000a6',
   ((now() + interval '1 hour') at time zone 'Europe/Warsaw')::time, 1, now() - interval '2 hours');
insert into medication_intakes (medication_id, schedule_id, local_date, planned_at, status, marked_at)
select '20000000-0000-0000-0000-0000000000a6', schedule_id, local_date, planned_at, 'taken', now() - interval '1 minute'
from private.scheduled_doses('20000000-0000-0000-0000-0000000000a6', now(), now() + interval '2 hours');
set local role authenticated;
select is_empty($$select * from get_dose_to_confirm('20000000-0000-0000-0000-0000000000a6')$$, 'a marked dose is not asked about');
select record_stock_count('20000000-0000-0000-0000-0000000000a6', 10, gen_random_uuid());
reset role;
select is((select quantity from private.medication_stock_at('20000000-0000-0000-0000-0000000000a6', now() + interval '2 hours')), 10::numeric, 'and is not subtracted twice');

-- Stranger
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}';
select throws_ok($$select create_medication(gen_random_uuid(), '10000000-0000-0000-0000-0000000000a1', '{"name":"x"}', '[{"time":"08:00","quantity":1}]')$$, '42501', null, 'stranger cannot add');
select throws_ok($$select create_medication('20000000-0000-0000-0000-0000000000a1', (select id from care_recipients limit 1), '{"name":"x"}')$$, '42501', null, 'or reuse an id');
select throws_ok($$select update_medication('20000000-0000-0000-0000-0000000000a1', '{"name":"x"}')$$, '42501', null, 'or edit');
select throws_ok($$select * from get_dose_to_confirm('20000000-0000-0000-0000-0000000000a1')$$, '42501', null, 'or look at doses');
select throws_ok($$select record_stock_count('20000000-0000-0000-0000-0000000000a1', 1, gen_random_uuid())$$, '42501', null, 'or count');
select is_empty($$select * from get_todays_doses('10000000-0000-0000-0000-0000000000a1')$$, 'and sees no doses');

reset role;
select * from finish();
rollback;
