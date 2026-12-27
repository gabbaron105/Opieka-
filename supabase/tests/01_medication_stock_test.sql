begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select no_plan();

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'a@test.local');
insert into care_recipients (id, family_id, full_name)
select '10000000-0000-0000-0000-000000000001', family_id, 'Mama' from family_members
where user_id = '00000000-0000-0000-0000-0000000000a1';

-- Creates a medication with one schedule row and a count; all times are Warsaw time.
create function pg_temp.med(p_n int, p_time time, p_dose numeric, p_count numeric, p_count_at timestamp,
  p_days smallint[] default '{1,2,3,4,5,6,7}') returns uuid language plpgsql as $$
declare v_id uuid := ('20000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'))::uuid;
begin
  insert into medications (id, care_recipient_id, name)
  values (v_id, '10000000-0000-0000-0000-000000000001', 'Lek ' || p_n);
  insert into medication_schedules (id, medication_id, time_of_day, days_of_week, dose_quantity, valid_from)
  values (('30000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'))::uuid, v_id, p_time, p_days, p_dose,
          '2025-01-01 00:00+01');
  if p_count is not null then
    insert into medication_stock_events (medication_id, kind, quantity, occurred_at, doses_cutoff_at, operation_id)
    values (v_id, 'count', p_count, p_count_at at time zone 'Europe/Warsaw',
            p_count_at at time zone 'Europe/Warsaw', gen_random_uuid());
  end if;
  return v_id;
end $$;
create function pg_temp.qty(p_id uuid, p_at timestamp) returns numeric language sql as
$$ select quantity from private.medication_stock_at(p_id, p_at at time zone 'Europe/Warsaw') $$;
create function pg_temp.ends(p_id uuid, p_at timestamp) returns date language sql as
$$ select runs_out_on from private.medication_stock_at(p_id, p_at at time zone 'Europe/Warsaw') $$;
create function pg_temp.st(p_id uuid, p_at timestamp) returns text language sql as
$$ select status from private.medication_stock_at(p_id, p_at at time zone 'Europe/Warsaw') $$;

-- 1. Basics and off-by-one days
select pg_temp.med(1, '08:00', 1, 10, '2026-03-02 12:00') as m \gset
select is(pg_temp.qty(:'m', '2026-03-03 07:59'), 10::numeric, 'nothing subtracted before the dose');
select is(pg_temp.qty(:'m', '2026-03-03 08:00'), 9::numeric, 'dose subtracted exactly at its time');
select is(pg_temp.qty(:'m', '2026-03-03 23:59'), 9::numeric, 'and only once that day');
select is(pg_temp.ends(:'m', '2026-03-02 12:00'), '2026-03-13'::date, '10 tablets cover 3-12 March, 13 March is missing');
select is(pg_temp.ends(:'m', '2026-03-03 08:01'), '2026-03-13'::date, 'end date does not move after a dose');
select is(pg_temp.ends(:'m', '2026-03-03 00:30'), '2026-03-13'::date, 'end date is stable just after local midnight');

-- 2. Warning threshold: default 7 days
select is(pg_temp.st(:'m', '2026-03-05 12:00'), 'ok', '8 days left: no warning');
select is(pg_temp.st(:'m', '2026-03-06 00:01'), 'low', '7 days left: warning');
select is(pg_temp.st(:'m', '2026-03-12 09:00'), 'out', 'empty box');
select is(pg_temp.qty(:'m', '2026-04-20 12:00'), 0::numeric, 'stock never goes below zero');
update medications set warning_days = 2 where id = :'m';
select is(pg_temp.st(:'m', '2026-03-06 00:01'), 'ok', 'threshold is configurable per medication');

-- 3. Taken is not subtracted twice, skipped is not subtracted
select pg_temp.med(2, '08:00', 1, 10, '2026-03-02 12:00') as m \gset
insert into medication_intakes (medication_id, schedule_id, local_date, planned_at, status, marked_at) values
  (:'m', '30000000-0000-0000-0000-000000000002', '2026-03-03', '2026-03-03 08:00+01', 'taken', '2026-03-03 08:05+01');
select is(pg_temp.qty(:'m', '2026-03-03 12:00'), 9::numeric, 'marking as taken does not subtract again');
insert into medication_intakes (medication_id, schedule_id, local_date, planned_at, status, marked_at) values
  (:'m', '30000000-0000-0000-0000-000000000002', '2026-03-04', '2026-03-04 08:00+01', 'skipped', '2026-03-04 08:05+01');
select is(pg_temp.qty(:'m', '2026-03-04 12:00'), 9::numeric, 'skipped dose stays in the box');
select is(pg_temp.ends(:'m', '2026-03-04 12:00'), '2026-03-14'::date, 'skipping moves the end date by a day');
select throws_ok($$insert into medication_intakes (medication_id, schedule_id, local_date, planned_at, status)
  values ('20000000-0000-0000-0000-000000000002', '30000000-0000-0000-0000-000000000002', '2026-03-03', '2026-03-03 08:00+01', 'taken')$$,
  '23505', null, 'the same dose cannot be stored twice');

-- 4. Dose taken early, then the box is counted
select pg_temp.med(3, '08:00', 1, null, null) as m \gset
insert into medication_intakes (medication_id, schedule_id, local_date, planned_at, status, marked_at) values
  (:'m', '30000000-0000-0000-0000-000000000003', '2026-03-03', '2026-03-03 08:00+01', 'taken', '2026-03-03 07:40+01');
insert into medication_stock_events (medication_id, kind, quantity, occurred_at, doses_cutoff_at, operation_id)
values (:'m', 'count', 5, '2026-03-03 07:50+01', '2026-03-03 07:50+01', gen_random_uuid());
select is(pg_temp.qty(:'m', '2026-03-03 09:00'), 5::numeric, 'dose marked before the count is not subtracted after it');
insert into medication_stock_events (medication_id, kind, quantity, occurred_at, doses_cutoff_at, operation_id)
values (:'m', 'count', 7, '2026-03-04 08:30+01', '2026-03-04 07:59+01', gen_random_uuid());
select is(pg_temp.qty(:'m', '2026-03-04 09:00'), 6::numeric, 'count can say that today''s dose is still in the box');

-- 5. Half tablets and different doses at different times
select pg_temp.med(4, '08:00', 0.5, 6, '2026-03-02 00:00') as m \gset
insert into medication_schedules (medication_id, time_of_day, dose_quantity, valid_from)
values (:'m', '20:00', 1, '2025-01-01 00:00+01');
select is(pg_temp.qty(:'m', '2026-03-02 12:00'), 5.5, 'half a tablet in the morning');
select is(pg_temp.qty(:'m', '2026-03-02 21:00'), 4.5, 'a whole one in the evening');
select is(pg_temp.ends(:'m', '2026-03-02 00:00'), '2026-03-06'::date, '6 tablets at 1.5 a day last 4 days');

-- 6. Selected weekdays (Mon and Thu; 2 March 2026 is a Monday)
select pg_temp.med(5, '08:00', 1, 3, '2026-03-02 00:00', '{1,4}') as m \gset
select is(pg_temp.qty(:'m', '2026-03-04 12:00'), 2::numeric, 'only Monday counted');
select is(pg_temp.ends(:'m', '2026-03-02 00:00'), '2026-03-12'::date, 'Mon, Thu, Mon covered; next Thu missing');

-- 7. DST: spring change on 29 March 2026, autumn change on 25 October 2026
select pg_temp.med(6, '08:00', 1, 10, '2026-03-28 12:00') as m \gset
select is((select planned_at from private.scheduled_doses(:'m', '2026-03-28 12:00+01', '2026-03-29 12:00+02')),
  '2026-03-29 06:00+00'::timestamptz, '08:00 stays 08:00 local after the change');
select pg_temp.med(7, '02:30', 1, 10, '2026-03-28 12:00') as m \gset
select is(pg_temp.qty(:'m', '2026-03-30 12:00'), 8::numeric, 'dose in the missing hour counted once');
select pg_temp.med(8, '02:30', 1, 10, '2026-10-24 12:00') as m \gset
select is(pg_temp.qty(:'m', '2026-10-25 12:00'), 9::numeric, 'dose in the repeated hour counted once');
select pg_temp.med(9, '23:30', 1, 10, '2026-07-01 12:00') as m \gset
select is(pg_temp.ends(:'m', '2026-07-01 12:00'), '2026-07-11'::date, 'late evening dose belongs to the local day, not the UTC day');

-- 8. An empty box does not build up debt
select pg_temp.med(10, '08:00', 1, 2, '2026-03-02 12:00') as m \gset
insert into medication_stock_events (medication_id, kind, quantity, occurred_at, operation_id)
values (:'m', 'purchase', 30, '2026-03-10 12:00+01', gen_random_uuid());
select is(pg_temp.qty(:'m', '2026-03-10 13:00'), 30::numeric, 'purchase after running out is fully available');
insert into medication_stock_events (medication_id, kind, quantity, occurred_at, operation_id)
values (:'m', 'adjustment', -1, '2026-03-10 14:00+01', gen_random_uuid());
select is(pg_temp.qty(:'m', '2026-03-10 15:00'), 29::numeric, 'adjustment is relative');

-- 9. Schedule change does not rewrite the past
select pg_temp.med(11, '08:00', 1, 20, '2026-03-02 12:00') as m \gset
update medication_schedules set valid_to = '2026-03-05 12:00+01' where medication_id = :'m';
insert into medication_schedules (medication_id, time_of_day, dose_quantity, valid_from)
values (:'m', '08:00', 2, '2026-03-05 12:00+01');
select is(pg_temp.qty(:'m', '2026-03-06 12:00'), 15::numeric, '3 old doses of 1 and 1 new dose of 2');

-- 10. As-needed, unknown and finite courses
select pg_temp.med(12, '08:00', 1, null, null) as m \gset
select is(pg_temp.st(:'m', '2026-03-06 12:00'), 'unknown', 'no stock entered yet');
select is(pg_temp.qty(:'m', '2026-03-06 12:00'), null::numeric, 'and no invented number');
select pg_temp.med(13, '08:00', 1, 10, '2026-03-02 12:00') as m \gset
update medications set end_date = '2026-03-05' where id = :'m';
select is(pg_temp.ends(:'m', '2026-03-02 12:00'), null::date, 'enough for the whole course: no end date');
select is(pg_temp.qty(:'m', '2026-03-20 12:00'), 7::numeric, 'nothing subtracted after the course');
insert into medications (id, care_recipient_id, name, is_as_needed)
values ('20000000-0000-0000-0000-000000000014', '10000000-0000-0000-0000-000000000001', 'Doraźny', true);

-- 11. Public functions: retries and permissions of a real user
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select lives_ok($$select record_stock_event('20000000-0000-0000-0000-000000000014', 'count', 10, '40000000-0000-0000-0000-000000000001')$$, 'count saved');
select lives_ok($$select record_stock_event('20000000-0000-0000-0000-000000000014', 'purchase', 20, '40000000-0000-0000-0000-000000000002')$$, 'purchase saved');
select lives_ok($$select record_stock_event('20000000-0000-0000-0000-000000000014', 'purchase', 20, '40000000-0000-0000-0000-000000000002')$$, 'retry accepted');
select is((select quantity from get_medication_stock('10000000-0000-0000-0000-000000000001')
  where medication_id = '20000000-0000-0000-0000-000000000014'), 30::numeric, 'retry did not double the purchase');
select is((select status || coalesce(runs_out_on::text, '') from get_medication_stock('10000000-0000-0000-0000-000000000001')
  where medication_id = '20000000-0000-0000-0000-000000000014'), 'as_needed', 'as-needed has no end date');
select throws_ok($$select record_stock_event('20000000-0000-0000-0000-000000000001', 'purchase', 20, '40000000-0000-0000-0000-000000000002')$$,
  '22023', 'operation_id_conflict', 'operation id cannot be reused for another medication');
select throws_ok($$select set_medication_schedule('20000000-0000-0000-0000-000000000014', '[{"time":"08:00","quantity":1}]')$$,
  '22023', 'schedule_not_allowed', 'as-needed medication has no schedule');
select lives_ok($$select set_medication_schedule('20000000-0000-0000-0000-000000000012',
  '[{"time":"08:00","quantity":0.5},{"time":"20:00","quantity":1,"days":[1,3]}]')$$, 'schedule replaced');
select is((select count(*) from medication_schedules
  where medication_id = '20000000-0000-0000-0000-000000000012' and valid_to is null), 2::bigint, 'only the new version is open');

-- Marking doses: skip tomorrow's dose twice, then undo
select mark_scheduled_dose('30000000-0000-0000-0000-000000000001', (now() at time zone 'Europe/Warsaw')::date + 1, 'skipped');
select mark_scheduled_dose('30000000-0000-0000-0000-000000000001', (now() at time zone 'Europe/Warsaw')::date + 1, 'skipped');
select is((select count(*) from medication_intakes where medication_id = '20000000-0000-0000-0000-000000000001'), 1::bigint, 'double click stores one mark');
select mark_scheduled_dose('30000000-0000-0000-0000-000000000001', (now() at time zone 'Europe/Warsaw')::date + 1, null);
select is((select count(*) from medication_intakes where medication_id = '20000000-0000-0000-0000-000000000001'), 0::bigint, 'mark can be removed');
select throws_ok($$select mark_scheduled_dose('30000000-0000-0000-0000-000000000005', '2026-03-03', 'taken')$$,
  '22023', 'dose_not_planned', 'cannot mark a dose on a day without one');

select * from finish();
rollback;
