-- Task claiming and guest links. Guests never touch tables: an Edge Function
-- calls the guest_* functions with the service role.

create function private.assert_task_access(p_task_id uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (
    select 1 from public.tasks
    where id = p_task_id and care_recipient_id in (select private.my_recipient_ids())
  ) then
    raise exception 'task_not_found' using errcode = '42501';
  end if;
end $$;

-- True when the caller has the task afterwards; false when someone else was first.
create function public.claim_task(p_task_id uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  perform private.assert_task_access(p_task_id);
  update public.tasks
     set status = 'claimed', assignee_user_id = (select auth.uid()), claimed_at = now()
   where id = p_task_id and status = 'open';
  return exists (select 1 from public.tasks
                 where id = p_task_id and status = 'claimed'
                   and assignee_user_id = (select auth.uid()));
end $$;

-- open releases the task (also one taken by a guest); done and cancelled close it.
create function public.set_task_status(p_task_id uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.assert_task_access(p_task_id);
  if p_status = 'open' then
    update public.tasks
       set status = 'open', assignee_user_id = null, assignee_guest_name = null,
           claimed_at = null, claim_operation_id = null, completed_at = null
     where id = p_task_id;
  elsif p_status = 'done' then
    update public.tasks
       set status = 'done', completed_at = now(),
           assignee_user_id = case when assignee_guest_name is null
                                   then coalesce(assignee_user_id, (select auth.uid())) end
     where id = p_task_id and status in ('open', 'claimed');
  elsif p_status = 'cancelled' then
    update public.tasks set status = 'cancelled'
     where id = p_task_id and status in ('open', 'claimed');
  else
    raise exception 'invalid_status' using errcode = '22023';
  end if;
end $$;

-- Returns the token once; only its hash is stored.
create function public.create_share_link(p_task_id uuid, p_valid_hours integer default 168)
returns table (link_id uuid, token text, expires_at timestamptz)
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_token text := translate(encode(extensions.gen_random_bytes(32), 'base64'), '+/=', '-_');
begin
  perform private.assert_task_access(p_task_id);
  if p_valid_hours is null or p_valid_hours not between 1 and 720 then
    raise exception 'invalid_validity' using errcode = '22023';
  end if;
  return query
  insert into public.share_links as l (task_id, token_hash, expires_at, created_by)
  values (p_task_id, extensions.digest(v_token, 'sha256'),
          now() + make_interval(hours => p_valid_hours), (select auth.uid()))
  returning l.id, v_token, l.expires_at;
end $$;

create function public.revoke_share_link(p_link_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.assert_task_access((select task_id from public.share_links where id = p_link_id));
  update public.share_links set revoked_at = now()
   where id = p_link_id and revoked_at is null;
end $$;

create function private.task_for_token(p_token text) returns uuid
language sql stable security definer set search_path = '' as $$
  select task_id from public.share_links
  where token_hash = extensions.digest(p_token, 'sha256')
    and revoked_at is null and expires_at > now()
$$;

-- Read-only. No row means the link is invalid, expired or revoked.
-- Returns only what is needed to do this one thing.
create function public.guest_get_request(p_token text)
returns table (kind text, title text, details text, due_at timestamptz, is_available boolean,
               medication_name text, medication_strength text, medication_form text,
               appointment_at timestamptz, appointment_location text, timezone text)
language sql stable security definer set search_path = '' as $$
  select t.kind, t.title, t.details, t.due_at, t.status = 'open',
         case when t.kind = 'buy_medication' then m.name end,
         case when t.kind = 'buy_medication' then m.strength end,
         case when t.kind = 'buy_medication' then m.form end,
         case when t.kind = 'drive' then a.starts_at end,
         case when t.kind = 'drive' then a.location end,
         r.timezone
  from public.tasks t
  join public.care_recipients r on r.id = t.care_recipient_id
  left join public.medications m on m.id = t.medication_id
  left join public.appointments a on a.id = t.appointment_id
  where t.id = private.task_for_token(p_token) and t.status <> 'cancelled'
$$;

-- claimed | already_taken | not_available
-- The conditional update lets exactly one of several simultaneous guests win.
-- A retry with the same p_operation_id still reports success to the winner.
create function public.guest_claim_request(p_token text, p_guest_name text, p_operation_id uuid)
returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_task_id uuid := private.task_for_token(p_token);
  v_task record;
begin
  if p_operation_id is null or p_guest_name is null
     or char_length(btrim(p_guest_name)) not between 1 and 60 then
    raise exception 'invalid_guest_data' using errcode = '22023';
  end if;
  if v_task_id is null then return 'not_available'; end if;

  update public.tasks
     set status = 'claimed', assignee_guest_name = btrim(p_guest_name),
         claimed_at = now(), claim_operation_id = p_operation_id
   where id = v_task_id and status = 'open';
  if found then return 'claimed'; end if;

  select status, claim_operation_id into v_task from public.tasks where id = v_task_id;
  if v_task.status is null or v_task.status = 'cancelled' then return 'not_available'; end if;
  if v_task.claim_operation_id = p_operation_id then return 'claimed'; end if;
  return 'already_taken';
end $$;

-- True while the caller is within the limit. p_bucket must not contain a raw IP
-- address or token; the Edge Function passes a hash.
create function public.guest_check_rate_limit(
  p_bucket text, p_max_requests integer default 30, p_window_seconds integer default 60)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_window timestamptz := to_timestamp(
    floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds);
  v_count integer;
begin
  delete from private.guest_rate_limits where window_start < now() - interval '1 day';
  insert into private.guest_rate_limits as l (bucket, window_start) values (p_bucket, v_window)
  on conflict (bucket, window_start) do update set request_count = l.request_count + 1
  returning request_count into v_count;
  return v_count <= p_max_requests;
end $$;

revoke all on function
  private.assert_task_access(uuid), private.task_for_token(text),
  public.claim_task(uuid), public.set_task_status(uuid, text),
  public.create_share_link(uuid, integer), public.revoke_share_link(uuid),
  public.guest_get_request(text), public.guest_claim_request(text, text, uuid),
  public.guest_check_rate_limit(text, integer, integer)
from public, anon, authenticated, service_role;

grant execute on function
  public.claim_task(uuid), public.set_task_status(uuid, text),
  public.create_share_link(uuid, integer), public.revoke_share_link(uuid)
to authenticated;

grant execute on function
  public.guest_get_request(text), public.guest_claim_request(text, text, uuid),
  public.guest_check_rate_limit(text, integer, integer)
to service_role;
