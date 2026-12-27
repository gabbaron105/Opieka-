-- Core tables. Access rules live in the next migration; nothing is reachable
-- through the API until it is granted there.

create extension if not exists pgcrypto with schema extensions;

create schema if not exists private;
revoke all on schema private from public;

-- New functions must be granted explicitly.
alter default privileges for role postgres revoke execute on functions from public;

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 80),
  avatar_path text,
  created_at timestamptz not null default now()
);

create table public.families (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.family_members (
  family_id uuid not null references public.families (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null default 'member' check (role in ('admin', 'member')),
  joined_at timestamptz not null default now(),
  primary key (family_id, user_id)
);
create index on public.family_members (user_id);

create table public.invitations (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  code_hash bytea not null unique,
  expires_at timestamptz not null,
  max_uses integer not null default 1 check (max_uses > 0),
  use_count integer not null default 0 check (use_count between 0 and max_uses),
  revoked_at timestamptz,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create index on public.invitations (family_id);

create table public.care_recipients (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  full_name text not null check (char_length(btrim(full_name)) between 1 and 120),
  birth_date date,
  allergies text,
  notes text,
  emergency_contact_name text,
  emergency_contact_phone text,
  timezone text not null default 'Europe/Warsaw',
  created_at timestamptz not null default now()
);
create index on public.care_recipients (family_id);

-- The (id, care_recipient_id) keys let other tables guarantee that linked
-- records belong to the same person.
create table public.medications (
  id uuid primary key default gen_random_uuid(),
  care_recipient_id uuid not null references public.care_recipients (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 160),
  strength text,
  form text,
  unit text not null default 'tabletka',
  instructions text,
  start_date date,
  end_date date,
  warning_days integer not null default 7 check (warning_days between 0 and 90),
  is_as_needed boolean not null default false,
  is_active boolean not null default true,
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  unique (id, care_recipient_id),
  check (end_date is null or start_date is null or end_date >= start_date)
);
create index on public.medications (care_recipient_id);

-- Versioned: a change closes old rows and adds new ones, so the past is never
-- recalculated. A dose belongs to a row when valid_from <= planned_at < valid_to.
create table public.medication_schedules (
  id uuid primary key default gen_random_uuid(),
  medication_id uuid not null references public.medications (id) on delete cascade,
  time_of_day time not null,
  days_of_week smallint[] not null default '{1,2,3,4,5,6,7}'
    check (cardinality(days_of_week) between 1 and 7
           and days_of_week <@ '{1,2,3,4,5,6,7}'::smallint[]),
  dose_quantity numeric(10, 3) not null check (dose_quantity > 0),
  valid_from timestamptz not null default now(),
  valid_to timestamptz,
  created_at timestamptz not null default now(),
  unique (id, medication_id),
  check (valid_to is null or valid_to >= valid_from)
);
create index on public.medication_schedules (medication_id);

-- count:      "there are exactly N now" (absolute, becomes the new baseline)
-- purchase:   N added
-- adjustment: relative correction, e.g. a lost tablet
create table public.medication_stock_events (
  id bigint generated always as identity primary key,
  medication_id uuid not null references public.medications (id) on delete cascade,
  kind text not null check (kind in ('count', 'purchase', 'adjustment')),
  quantity numeric(10, 3) not null,
  occurred_at timestamptz not null default now(),
  -- count only: doses planned up to this moment are already reflected in it
  doses_cutoff_at timestamptz,
  operation_id uuid not null unique,
  note text,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  check (case kind when 'count' then quantity >= 0
                   when 'purchase' then quantity > 0
                   else quantity <> 0 end),
  check ((kind = 'count') = (doses_cutoff_at is not null)),
  check (doses_cutoff_at between occurred_at - interval '12 hours'
                             and occurred_at + interval '12 hours')
);
create index on public.medication_stock_events (medication_id, occurred_at, id);

-- Scheduled dose: schedule_id + local_date is its identity.
-- As-needed dose: no schedule, has its own quantity and operation_id.
create table public.medication_intakes (
  id uuid primary key default gen_random_uuid(),
  medication_id uuid not null references public.medications (id) on delete cascade,
  schedule_id uuid,
  local_date date,
  planned_at timestamptz,
  status text not null check (status in ('taken', 'skipped')),
  quantity numeric(10, 3) check (quantity > 0),
  taken_at timestamptz,
  marked_at timestamptz not null default now(),
  marked_by uuid references public.profiles (id) on delete set null,
  operation_id uuid unique,
  foreign key (schedule_id, medication_id)
    references public.medication_schedules (id, medication_id) on delete cascade,
  unique (schedule_id, local_date),
  check (
    (schedule_id is not null and local_date is not null and planned_at is not null
      and quantity is null and operation_id is null)
    or
    (schedule_id is null and local_date is null and planned_at is null
      and status = 'taken' and quantity is not null and taken_at is not null
      and operation_id is not null)
  )
);
create index on public.medication_intakes (medication_id);

create table public.appointments (
  id uuid primary key default gen_random_uuid(),
  care_recipient_id uuid not null references public.care_recipients (id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  doctor text,
  location text,
  starts_at timestamptz not null,
  status text not null default 'scheduled' check (status in ('scheduled', 'done', 'cancelled')),
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  unique (id, care_recipient_id)
);
create index on public.appointments (care_recipient_id, starts_at);

create table public.visit_notes (
  id uuid primary key default gen_random_uuid(),
  appointment_id uuid not null references public.appointments (id) on delete cascade,
  recommendations text not null default '',
  next_steps text not null default '',
  author_id uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create index on public.visit_notes (appointment_id);

-- Who drives to an appointment is stored only here, as a task of kind 'drive'.
create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  care_recipient_id uuid not null references public.care_recipients (id) on delete cascade,
  kind text not null default 'other' check (kind in ('buy_medication', 'drive', 'other')),
  title text not null check (char_length(btrim(title)) between 1 and 160),
  details text,
  due_at timestamptz,
  status text not null default 'open' check (status in ('open', 'claimed', 'done', 'cancelled')),
  assignee_user_id uuid references public.profiles (id) on delete set null,
  assignee_guest_name text check (char_length(btrim(assignee_guest_name)) between 1 and 60),
  claimed_at timestamptz,
  claim_operation_id uuid,
  completed_at timestamptz,
  medication_id uuid,
  appointment_id uuid,
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  unique (id, care_recipient_id),
  foreign key (medication_id, care_recipient_id)
    references public.medications (id, care_recipient_id) on delete set null (medication_id),
  foreign key (appointment_id, care_recipient_id)
    references public.appointments (id, care_recipient_id) on delete cascade,
  check (num_nonnulls(assignee_user_id, assignee_guest_name) <= 1),
  check (status <> 'open' or num_nonnulls(assignee_user_id, assignee_guest_name) = 0),
  check (kind <> 'drive' or appointment_id is not null)
);
create index on public.tasks (care_recipient_id, status);
create unique index tasks_one_drive_per_appointment
  on public.tasks (appointment_id) where kind = 'drive' and status <> 'cancelled';

create table public.share_links (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.tasks (id) on delete cascade,
  token_hash bytea not null unique,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create index on public.share_links (task_id);

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  care_recipient_id uuid not null references public.care_recipients (id) on delete cascade,
  amount_minor integer not null check (amount_minor > 0), -- grosze
  currency char(3) not null default 'PLN' check (currency ~ '^[A-Z]{3}$'),
  description text not null check (char_length(btrim(description)) between 1 and 200),
  paid_by_user_id uuid references public.profiles (id) on delete set null,
  paid_by_name text,
  spent_on date not null,
  receipt_path text,
  task_id uuid,
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (task_id, care_recipient_id)
    references public.tasks (id, care_recipient_id) on delete set null (task_id),
  check (receipt_path is null or split_part(receipt_path, '/', 1) = care_recipient_id::text)
);
create index on public.expenses (care_recipient_id, spent_on);

create table public.comments (
  id uuid primary key default gen_random_uuid(),
  care_recipient_id uuid not null references public.care_recipients (id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 2000),
  medication_id uuid,
  appointment_id uuid,
  task_id uuid,
  author_id uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (medication_id, care_recipient_id)
    references public.medications (id, care_recipient_id) on delete cascade,
  foreign key (appointment_id, care_recipient_id)
    references public.appointments (id, care_recipient_id) on delete cascade,
  foreign key (task_id, care_recipient_id)
    references public.tasks (id, care_recipient_id) on delete cascade,
  check (num_nonnulls(medication_id, appointment_id, task_id) = 1)
);
create index on public.comments (care_recipient_id);

create table public.documents (
  id uuid primary key default gen_random_uuid(),
  care_recipient_id uuid not null references public.care_recipients (id) on delete cascade,
  appointment_id uuid,
  title text not null check (char_length(btrim(title)) between 1 and 200),
  storage_path text not null unique,
  mime_type text not null,
  uploaded_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (appointment_id, care_recipient_id)
    references public.appointments (id, care_recipient_id) on delete set null (appointment_id),
  check (split_part(storage_path, '/', 1) = care_recipient_id::text)
);
create index on public.documents (care_recipient_id);

create table public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  token text not null unique,
  platform text not null check (platform in ('ios', 'android', 'web')),
  created_at timestamptz not null default now()
);
create index on public.device_tokens (user_id);

create table private.guest_rate_limits (
  bucket text not null,
  window_start timestamptz not null,
  request_count integer not null default 1,
  primary key (bucket, window_start)
);

-- Reject unknown time zones up front; a bad one would break every calculation.
create function private.check_timezone() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from pg_catalog.pg_timezone_names where name = new.timezone) then
    raise exception 'unknown_timezone' using errcode = '22023';
  end if;
  return new;
end $$;
create trigger check_timezone before insert or update of timezone on public.care_recipients
  for each row execute function private.check_timezone();

-- Stopping a medication stops its consumption from that moment.
create function private.close_schedules_when_inactive() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.medication_schedules
     set valid_to = greatest(valid_from, now())
   where medication_id = new.id and (valid_to is null or valid_to > now());
  return null;
end $$;
create trigger close_schedules_when_inactive after update of is_active on public.medications
  for each row when (old.is_active and not new.is_active)
  execute function private.close_schedules_when_inactive();

-- Every new account gets a profile and its own family, so one person can start alone.
create function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_family_id uuid;
begin
  insert into public.profiles (id, display_name)
  values (new.id, left(coalesce(new.raw_user_meta_data ->> 'display_name',
                                new.raw_user_meta_data ->> 'full_name', ''), 80));
  insert into public.families (name, created_by) values ('Moja rodzina', new.id)
  returning id into v_family_id;
  insert into public.family_members (family_id, user_id, role)
  values (v_family_id, new.id, 'admin');
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function private.handle_new_user();
