begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select no_plan();

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'a@test.local');
insert into care_recipients (id, family_id, full_name, allergies)
select '10000000-0000-0000-0000-0000000000a1', family_id, 'Mama', 'penicylina' from family_members
where user_id = '00000000-0000-0000-0000-0000000000a1';
insert into medications (id, care_recipient_id, name, strength) values
  ('20000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1', 'Lek A', '5 mg');
insert into tasks (id, care_recipient_id, kind, title, medication_id) values
  ('60000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-0000000000a1', 'buy_medication', 'Kup lek', '20000000-0000-0000-0000-0000000000a1'),
  ('60000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-0000000000a1', 'other', 'Inna sprawa', '20000000-0000-0000-0000-0000000000a1');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}';
select link_id as l1, token as t1 from create_share_link('60000000-0000-0000-0000-000000000001') \gset
select link_id as l2, token as t2 from create_share_link('60000000-0000-0000-0000-000000000002') \gset
select throws_ok(format('select * from guest_get_request(%L)', :'t1'), '42501', null, 'guest functions are server-only');
select throws_ok(format('select guest_claim_request(%L, %L, gen_random_uuid())', :'t1', 'x'), '42501', null, 'claiming is server-only');
reset role;

select ok(length(:'t1') >= 43 and :'t1' <> :'t2', 'token is long and unique');
select is((select count(*) from share_links where token_hash = convert_to(:'t1', 'UTF8')), 0::bigint, 'raw token is not stored');
select is((select count(*) from share_links where token_hash = digest(:'t1', 'sha256')), 1::bigint, 'only its hash is');

set local role service_role;
select throws_ok('select * from public.medications', '42501', null, 'guest server role cannot read tables');
select is((select medication_name from guest_get_request(:'t1')), 'Lek A', 'guest sees what to buy');
select is((select medication_name from guest_get_request(:'t2')), null, 'other requests do not reveal the medication');
select ok((select to_jsonb(g)::text not like '%penicylina%' and to_jsonb(g)::text not like '%Mama%' from guest_get_request(:'t1') g), 'no family data in the response');
select is_empty($$select * from guest_get_request('wrong')$$, 'wrong token shows nothing');
reset role;
select is((select status from tasks where id = '60000000-0000-0000-0000-000000000001'), 'open', 'opening the link changes nothing');

set local role service_role;
select throws_ok(format('select guest_claim_request(%L, %L, gen_random_uuid())', :'t1', '  '), '22023', null, 'name is required');
select is(guest_claim_request(:'t1', ' Ania ', '80000000-0000-0000-0000-000000000001'), 'claimed', 'first guest gets it');
select is(guest_claim_request(:'t1', 'Ania', '80000000-0000-0000-0000-000000000001'), 'claimed', 'retry of the same click still succeeds');
select is(guest_claim_request(:'t1', 'Piotr', '80000000-0000-0000-0000-000000000002'), 'already_taken', 'second guest is told it is taken');
select is((select is_available from guest_get_request(:'t1')), false, 'page shows it is taken');
select ok((select to_jsonb(g)::text not like '%Ania%' from guest_get_request(:'t1') g), 'without the other guest''s name');
reset role;
select is((select assignee_guest_name from tasks where id = '60000000-0000-0000-0000-000000000001'), 'Ania', 'organizer sees who took it');
select is((select status from tasks where id = '60000000-0000-0000-0000-000000000002'), 'open', 'the link affects only its own task');

set local role authenticated;
select lives_ok($$select set_task_status('60000000-0000-0000-0000-000000000001', 'open')$$, 'organizer can undo');
select revoke_share_link(:'l1');
reset role;
update share_links set expires_at = now() - interval '1 second' where id = :'l2';
set local role service_role;
select is(guest_claim_request(:'t1', 'Ania', gen_random_uuid()), 'not_available', 'revoked link does not work');
select is_empty(format('select * from guest_get_request(%L)', :'t1'), 'revoked link shows nothing');
select is(guest_claim_request(:'t2', 'Ania', gen_random_uuid()), 'not_available', 'expired link does not work');

select ok(guest_check_rate_limit('t', 2, 3600), 'request 1 allowed');
select ok(guest_check_rate_limit('t', 2, 3600), 'request 2 allowed');
select ok(not guest_check_rate_limit('t', 2, 3600), 'request 3 blocked');
select ok(guest_check_rate_limit('other', 2, 3600), 'other guests are not affected');

reset role;
select * from finish();
rollback;
