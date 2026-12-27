-- Row Level Security plus explicit, column-level grants.
-- `anon` gets nothing. Guests go through functions callable only by the server.

create function private.my_family_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select family_id from public.family_members where user_id = (select auth.uid())
$$;

create function private.my_admin_family_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select family_id from public.family_members
  where user_id = (select auth.uid()) and role = 'admin'
$$;

create function private.my_recipient_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select r.id from public.care_recipients r
  join public.family_members m on m.family_id = r.family_id
  where m.user_id = (select auth.uid())
$$;

create function private.my_admin_recipient_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select r.id from public.care_recipients r
  join public.family_members m on m.family_id = r.family_id
  where m.user_id = (select auth.uid()) and m.role = 'admin'
$$;

create function private.my_relative_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select other.user_id from public.family_members mine
  join public.family_members other on other.family_id = mine.family_id
  where mine.user_id = (select auth.uid())
$$;

grant usage on schema private to authenticated;
revoke all on all functions in schema private from public;
grant execute on function
  private.my_family_ids(), private.my_admin_family_ids(), private.my_recipient_ids(),
  private.my_admin_recipient_ids(), private.my_relative_ids()
to authenticated;

alter table private.guest_rate_limits enable row level security;
alter table public.profiles enable row level security;
alter table public.families enable row level security;
alter table public.family_members enable row level security;
alter table public.invitations enable row level security;
alter table public.care_recipients enable row level security;
alter table public.medications enable row level security;
alter table public.medication_schedules enable row level security;
alter table public.medication_stock_events enable row level security;
alter table public.medication_intakes enable row level security;
alter table public.appointments enable row level security;
alter table public.visit_notes enable row level security;
alter table public.tasks enable row level security;
alter table public.share_links enable row level security;
alter table public.expenses enable row level security;
alter table public.comments enable row level security;
alter table public.documents enable row level security;
alter table public.device_tokens enable row level security;

revoke all on all tables in schema public from anon, authenticated;

-- profiles
grant select, update (display_name, avatar_path) on public.profiles to authenticated;
create policy profiles_select on public.profiles for select to authenticated
  using (id = (select auth.uid()) or id in (select private.my_relative_ids()));
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- families; membership changes only through functions (stage 6)
grant select, update (name) on public.families to authenticated;
create policy families_select on public.families for select to authenticated
  using (id in (select private.my_family_ids()));
create policy families_update on public.families for update to authenticated
  using (id in (select private.my_admin_family_ids()))
  with check (id in (select private.my_admin_family_ids()));

grant select on public.family_members to authenticated;
create policy family_members_select on public.family_members for select to authenticated
  using (family_id in (select private.my_family_ids()));

-- code_hash is deliberately not granted
grant select (id, family_id, expires_at, max_uses, use_count, revoked_at, created_by, created_at)
  on public.invitations to authenticated;
create policy invitations_select on public.invitations for select to authenticated
  using (family_id in (select private.my_admin_family_ids()));

-- care_recipients
grant select, delete on public.care_recipients to authenticated;
grant insert (family_id, full_name, birth_date, allergies, notes, emergency_contact_name,
              emergency_contact_phone, timezone) on public.care_recipients to authenticated;
grant update (full_name, birth_date, allergies, notes, emergency_contact_name,
              emergency_contact_phone, timezone) on public.care_recipients to authenticated;
create policy care_recipients_select on public.care_recipients for select to authenticated
  using (family_id in (select private.my_family_ids()));
create policy care_recipients_insert on public.care_recipients for insert to authenticated
  with check (family_id in (select private.my_family_ids()));
create policy care_recipients_update on public.care_recipients for update to authenticated
  using (family_id in (select private.my_family_ids()))
  with check (family_id in (select private.my_family_ids()));
create policy care_recipients_delete on public.care_recipients for delete to authenticated
  using (family_id in (select private.my_admin_family_ids()));

-- medications
grant select, delete on public.medications to authenticated;
grant insert (care_recipient_id, name, strength, form, unit, instructions, start_date, end_date,
              warning_days, is_as_needed) on public.medications to authenticated;
grant update (name, strength, form, unit, instructions, start_date, end_date, warning_days,
              is_active) on public.medications to authenticated;
create policy medications_select on public.medications for select to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()));
create policy medications_insert on public.medications for insert to authenticated
  with check (care_recipient_id in (select private.my_recipient_ids()));
create policy medications_update on public.medications for update to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()))
  with check (care_recipient_id in (select private.my_recipient_ids()));
create policy medications_delete on public.medications for delete to authenticated
  using (care_recipient_id in (select private.my_admin_recipient_ids()));

-- Medication history is read-only here; writes go through functions.
grant select on public.medication_schedules, public.medication_stock_events,
  public.medication_intakes to authenticated;
create policy medication_schedules_select on public.medication_schedules for select to authenticated
  using (medication_id in (select id from public.medications));
create policy medication_stock_events_select on public.medication_stock_events for select to authenticated
  using (medication_id in (select id from public.medications));
create policy medication_intakes_select on public.medication_intakes for select to authenticated
  using (medication_id in (select id from public.medications));

-- appointments
grant select, delete on public.appointments to authenticated;
grant insert (care_recipient_id, title, doctor, location, starts_at) on public.appointments to authenticated;
grant update (title, doctor, location, starts_at, status) on public.appointments to authenticated;
create policy appointments_select on public.appointments for select to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()));
create policy appointments_insert on public.appointments for insert to authenticated
  with check (care_recipient_id in (select private.my_recipient_ids()));
create policy appointments_update on public.appointments for update to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()))
  with check (care_recipient_id in (select private.my_recipient_ids()));
create policy appointments_delete on public.appointments for delete to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()));

-- visit_notes: everyone in the family reads, the author edits
grant select, delete, insert (appointment_id, recommendations, next_steps),
  update (recommendations, next_steps) on public.visit_notes to authenticated;
create policy visit_notes_select on public.visit_notes for select to authenticated
  using (appointment_id in (select id from public.appointments));
create policy visit_notes_insert on public.visit_notes for insert to authenticated
  with check (author_id = (select auth.uid())
              and appointment_id in (select id from public.appointments));
create policy visit_notes_update on public.visit_notes for update to authenticated
  using (author_id = (select auth.uid()) and appointment_id in (select id from public.appointments))
  with check (author_id = (select auth.uid()));
create policy visit_notes_delete on public.visit_notes for delete to authenticated
  using (author_id = (select auth.uid()) and appointment_id in (select id from public.appointments));

-- tasks: status and assignee change only through functions
grant select, delete on public.tasks to authenticated;
grant insert (care_recipient_id, kind, title, details, due_at, medication_id, appointment_id)
  on public.tasks to authenticated;
grant update (title, details, due_at) on public.tasks to authenticated;
create policy tasks_select on public.tasks for select to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()));
create policy tasks_insert on public.tasks for insert to authenticated
  with check (care_recipient_id in (select private.my_recipient_ids()));
create policy tasks_update on public.tasks for update to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()))
  with check (care_recipient_id in (select private.my_recipient_ids()));
create policy tasks_delete on public.tasks for delete to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()));

-- token_hash is deliberately not granted
grant select (id, task_id, expires_at, revoked_at, created_by, created_at)
  on public.share_links to authenticated;
create policy share_links_select on public.share_links for select to authenticated
  using (task_id in (select id from public.tasks));

-- expenses: creator or admin can change them
grant select, delete on public.expenses to authenticated;
grant insert (care_recipient_id, amount_minor, currency, description, paid_by_user_id, paid_by_name,
              spent_on, receipt_path, task_id) on public.expenses to authenticated;
grant update (amount_minor, currency, description, paid_by_user_id, paid_by_name, spent_on,
              receipt_path) on public.expenses to authenticated;
create policy expenses_select on public.expenses for select to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()));
create policy expenses_insert on public.expenses for insert to authenticated
  with check (care_recipient_id in (select private.my_recipient_ids())
              and (paid_by_user_id is null or paid_by_user_id in (select private.my_relative_ids())));
create policy expenses_update on public.expenses for update to authenticated
  using (care_recipient_id in (select private.my_admin_recipient_ids())
         or (created_by = (select auth.uid())
             and care_recipient_id in (select private.my_recipient_ids())))
  with check (care_recipient_id in (select private.my_recipient_ids())
              and (paid_by_user_id is null or paid_by_user_id in (select private.my_relative_ids())));
create policy expenses_delete on public.expenses for delete to authenticated
  using (care_recipient_id in (select private.my_admin_recipient_ids())
         or (created_by = (select auth.uid())
             and care_recipient_id in (select private.my_recipient_ids())));

-- comments
grant select, delete, insert (care_recipient_id, body, medication_id, appointment_id, task_id),
  update (body) on public.comments to authenticated;
create policy comments_select on public.comments for select to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()));
create policy comments_insert on public.comments for insert to authenticated
  with check (author_id = (select auth.uid())
              and care_recipient_id in (select private.my_recipient_ids()));
create policy comments_update on public.comments for update to authenticated
  using (author_id = (select auth.uid()) and care_recipient_id in (select private.my_recipient_ids()))
  with check (author_id = (select auth.uid()));
create policy comments_delete on public.comments for delete to authenticated
  using (author_id = (select auth.uid()) and care_recipient_id in (select private.my_recipient_ids()));

-- documents
grant select, delete, insert (care_recipient_id, appointment_id, title, storage_path, mime_type),
  update (title) on public.documents to authenticated;
create policy documents_select on public.documents for select to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()));
create policy documents_insert on public.documents for insert to authenticated
  with check (care_recipient_id in (select private.my_recipient_ids()));
create policy documents_update on public.documents for update to authenticated
  using (care_recipient_id in (select private.my_recipient_ids()))
  with check (care_recipient_id in (select private.my_recipient_ids()));
create policy documents_delete on public.documents for delete to authenticated
  using (care_recipient_id in (select private.my_admin_recipient_ids())
         or (uploaded_by = (select auth.uid())
             and care_recipient_id in (select private.my_recipient_ids())));

-- device_tokens
grant select, delete, insert (token, platform) on public.device_tokens to authenticated;
create policy device_tokens_own on public.device_tokens for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Private bucket; object names start with the care recipient id.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('family-files', 'family-files', false, 20971520,
        array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic']);
create policy family_files_select on storage.objects for select to authenticated
  using (bucket_id = 'family-files' and (storage.foldername(name))[1]
         in (select r::text from private.my_recipient_ids() r));
create policy family_files_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'family-files' and (storage.foldername(name))[1]
              in (select r::text from private.my_recipient_ids() r));
create policy family_files_delete on storage.objects for delete to authenticated
  using (bucket_id = 'family-files' and (
    (storage.foldername(name))[1] in (select r::text from private.my_admin_recipient_ids() r)
    or (owner_id = (select auth.uid())::text and (storage.foldername(name))[1]
        in (select r::text from private.my_recipient_ids() r))));
