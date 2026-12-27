begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select no_plan();

-- Every exposed table must have RLS, also the ones added later.
select is_empty($$select relname from pg_class where relnamespace = 'public'::regnamespace
  and relkind in ('r', 'p') and not relrowsecurity$$, 'RLS is on for every public table');
select is_empty($$select table_name, privilege_type from information_schema.role_table_grants
  where table_schema = 'public' and grantee = 'anon'$$, 'anon has no table grants');
select is_empty($$select p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace
  and has_function_privilege('anon', p.oid, 'execute')$$, 'anon cannot call any public function');

-- A and B each have their own family; C is a plain member of A's family.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'a@test.local'),
  ('00000000-0000-0000-0000-0000000000b1', 'b@test.local'),
  ('00000000-0000-0000-0000-0000000000c1', 'c@test.local');
select is((select count(*) from family_members where role = 'admin'
  and user_id = '00000000-0000-0000-0000-0000000000a1'), 1::bigint, 'signup creates a family with an admin');
insert into care_recipients (id, family_id, full_name)
select '10000000-0000-0000-0000-0000000000a1', family_id, 'Mama A' from family_members where user_id = '00000000-0000-0000-0000-0000000000a1';
insert into care_recipients (id, family_id, full_name)
select '10000000-0000-0000-0000-0000000000b1', family_id, 'Tata B' from family_members where user_id = '00000000-0000-0000-0000-0000000000b1';
insert into family_members (family_id, user_id)
select family_id, '00000000-0000-0000-0000-0000000000c1' from care_recipients where id = '10000000-0000-0000-0000-0000000000a1';

insert into medications (id, care_recipient_id, name) values ('20000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1', 'Tajny lek');
insert into medication_schedules (id, medication_id, time_of_day, dose_quantity) values ('30000000-0000-0000-0000-0000000000a1', '20000000-0000-0000-0000-0000000000a1', '08:00', 1);
insert into medication_stock_events (medication_id, kind, quantity, operation_id) values ('20000000-0000-0000-0000-0000000000a1', 'purchase', 5, gen_random_uuid());
insert into medication_intakes (medication_id, schedule_id, local_date, planned_at, status) values ('20000000-0000-0000-0000-0000000000a1', '30000000-0000-0000-0000-0000000000a1', '2026-03-03', '2026-03-03 07:00+00', 'taken');
insert into appointments (id, care_recipient_id, title, starts_at) values ('50000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1', 'Kardiolog', now());
insert into visit_notes (appointment_id, recommendations) values ('50000000-0000-0000-0000-0000000000a1', 'x');
insert into tasks (id, care_recipient_id, title) values ('60000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1', 'Zakupy');
insert into share_links (id, task_id, token_hash, expires_at) values ('70000000-0000-0000-0000-0000000000a1', '60000000-0000-0000-0000-0000000000a1', '\x01', now() + interval '1 day');
insert into invitations (family_id, code_hash, expires_at) select family_id, '\x02', now() + interval '1 day' from care_recipients where id = '10000000-0000-0000-0000-0000000000a1';
insert into expenses (care_recipient_id, amount_minor, description, spent_on, created_by) values ('10000000-0000-0000-0000-0000000000a1', 1999, 'Apteka', '2026-03-03', '00000000-0000-0000-0000-0000000000a1');
insert into comments (care_recipient_id, body, task_id, author_id) values ('10000000-0000-0000-0000-0000000000a1', 'x', '60000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a1');
insert into documents (care_recipient_id, title, storage_path, mime_type) values ('10000000-0000-0000-0000-0000000000a1', 'Wyniki', '10000000-0000-0000-0000-0000000000a1/x.pdf', 'application/pdf');
insert into device_tokens (user_id, token, platform) values ('00000000-0000-0000-0000-0000000000a1', 'tok', 'ios');
insert into storage.objects (bucket_id, name) values ('family-files', '10000000-0000-0000-0000-0000000000a1/x.pdf');

create function pg_temp.login(p text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p, 'role', 'authenticated')::text, true) $$;
grant execute on function pg_temp.login(text) to authenticated;

-- Constraint: linked records must belong to the same person
select throws_ok($$insert into comments (care_recipient_id, body, task_id) values
  ('10000000-0000-0000-0000-0000000000b1', 'x', '60000000-0000-0000-0000-0000000000a1')$$, '23503', null, 'no links across people');

-- Stranger B
set local role authenticated;
select pg_temp.login('b1');
select is_empty($$select id from care_recipients where id = '10000000-0000-0000-0000-0000000000a1'$$, 'B: care recipient hidden');
select is_empty('select id from medications', 'B: medications hidden');
select is_empty('select id from medication_schedules', 'B: schedules hidden');
select is_empty('select id from medication_stock_events', 'B: stock hidden');
select is_empty('select id from medication_intakes', 'B: intakes hidden');
select is_empty('select id from appointments', 'B: appointments hidden');
select is_empty('select id from visit_notes', 'B: notes hidden');
select is_empty('select id from tasks', 'B: tasks hidden');
select is_empty('select id from share_links', 'B: links hidden');
select is_empty('select id from invitations', 'B: invitations hidden');
select is_empty('select id from expenses', 'B: expenses hidden');
select is_empty('select id from comments', 'B: comments hidden');
select is_empty('select id from documents', 'B: documents hidden');
select is_empty('select id from device_tokens', 'B: device tokens hidden');
select is_empty($$select id from storage.objects where bucket_id = 'family-files'$$, 'B: files hidden');
select is((select count(*) from profiles), 1::bigint, 'B: sees only own profile');
select is((select count(*) from family_members), 1::bigint, 'B: sees only own membership');
select is_empty($$select * from get_medication_stock('10000000-0000-0000-0000-0000000000a1')$$, 'B: stock function returns nothing');
select throws_ok($$insert into medications (care_recipient_id, name) values ('10000000-0000-0000-0000-0000000000a1', 'x')$$, '42501', null, 'B: cannot add a medication');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('family-files', '10000000-0000-0000-0000-0000000000a1/y.pdf')$$, '42501', null, 'B: cannot upload');
select throws_ok($$select record_stock_event('20000000-0000-0000-0000-0000000000a1', 'purchase', 1, gen_random_uuid())$$, '42501', null, 'B: cannot change stock');
select throws_ok($$select set_medication_schedule('20000000-0000-0000-0000-0000000000a1', '[]')$$, '42501', null, 'B: cannot change schedule');
select throws_ok($$select mark_scheduled_dose('30000000-0000-0000-0000-0000000000a1', '2026-03-03', null)$$, '42501', null, 'B: cannot mark doses');
select throws_ok($$select record_as_needed_intake('20000000-0000-0000-0000-0000000000a1', 1, gen_random_uuid())$$, '42501', null, 'B: cannot record intake');
select throws_ok($$select claim_task('60000000-0000-0000-0000-0000000000a1')$$, '42501', null, 'B: cannot claim');
select throws_ok($$select set_task_status('60000000-0000-0000-0000-0000000000a1', 'done')$$, '42501', null, 'B: cannot close task');
select throws_ok($$select * from create_share_link('60000000-0000-0000-0000-0000000000a1')$$, '42501', null, 'B: cannot create link');
select throws_ok($$select revoke_share_link('70000000-0000-0000-0000-0000000000a1')$$, '42501', null, 'B: cannot revoke link');
update care_recipients set notes = 'hacked' where id = '10000000-0000-0000-0000-0000000000a1';
update medications set name = 'hacked';
update appointments set title = 'hacked';
delete from tasks;
delete from expenses;
reset role;
select is((select count(*) from care_recipients where notes = 'hacked') + (select count(*) from medications where name = 'hacked')
  + (select count(*) from appointments where title = 'hacked'), 0::bigint, 'B: updates changed nothing');
select is((select count(*) from tasks where care_recipient_id = '10000000-0000-0000-0000-0000000000a1') + (select count(*) from expenses where care_recipient_id = '10000000-0000-0000-0000-0000000000a1'), 2::bigint, 'B: deletes removed nothing');

-- Plain member C
set local role authenticated;
select pg_temp.login('c1');
select is((select count(*) from medications), 1::bigint, 'C: member sees medications');
select is((select count(*) from storage.objects where bucket_id = 'family-files'), 1::bigint, 'C: member sees files');
select is_empty('select id from invitations', 'C: only admins see invitations');
select throws_ok('select token_hash from share_links', '42501', null, 'C: token hash is not readable');
select throws_ok('select code_hash from invitations', '42501', null, 'C: code hash is not readable');
select throws_ok($$update family_members set role = 'admin'$$, '42501', null, 'C: cannot become admin');
select throws_ok($$update tasks set status = 'done'$$, '42501', null, 'C: status only through functions');
select throws_ok($$insert into medication_stock_events (medication_id, kind, quantity, operation_id) values
  ('20000000-0000-0000-0000-0000000000a1', 'purchase', 5, gen_random_uuid())$$, '42501', null, 'C: stock only through functions');
select throws_ok($$update care_recipients set family_id = gen_random_uuid()$$, '42501', null, 'C: cannot move a person to another family');
update comments set body = 'changed';
delete from expenses;
delete from medications;
reset role;
select is((select body from comments where care_recipient_id = '10000000-0000-0000-0000-0000000000a1'), 'x', 'C: cannot edit someone else''s comment');
select is((select count(*) from expenses where care_recipient_id = '10000000-0000-0000-0000-0000000000a1') + (select count(*) from medications where care_recipient_id = '10000000-0000-0000-0000-0000000000a1'), 2::bigint, 'C: cannot delete someone else''s expense or a medication');

-- Admin A works normally
set local role authenticated;
select pg_temp.login('a1');
select lives_ok($$insert into medications (care_recipient_id, name) values ('10000000-0000-0000-0000-0000000000a1', 'Nowy')$$, 'A: can add a medication');
select is((select count(*) from invitations where id is not null), 1::bigint, 'A: sees invitations');
select ok(claim_task('60000000-0000-0000-0000-0000000000a1'), 'A: claims a task');
select pg_temp.login('c1');
select ok(not claim_task('60000000-0000-0000-0000-0000000000a1'), 'C: is told that the task is taken');

-- No session at all
reset role;
set local role anon;
select throws_ok('select * from public.medications', '42501', null, 'anon: no table access');

reset role;
select * from finish();
rollback;
