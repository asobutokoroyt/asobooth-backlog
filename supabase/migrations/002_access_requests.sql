-- 002 アクセスのリクエスト(2026-12-19)
-- schema.sql を流したあとのDBに、これを1回だけ流す。

drop function if exists hook_allow_only_members(jsonb);
revoke select on public.members from supabase_auth_admin;

create table access_requests (
  id           bigint generated always as identity primary key,
  email        text not null unique default lower(auth.jwt() ->> 'email') check (email = lower(email)),
  display_name text not null check (length(display_name) between 1 and 40),
  message      text not null default '' check (length(message) <= 300),
  status       text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at   timestamptz not null default now(),
  decided_at   timestamptz,
  decided_by   uuid references members(id)
);

alter table access_requests enable row level security;
revoke all on access_requests from anon;
grant select, insert, update on access_requests to authenticated;

create policy access_requests_select on access_requests for select
  using (email = lower(auth.jwt() ->> 'email') or is_admin());
create policy access_requests_insert on access_requests for insert
  with check (
    email = lower(auth.jwt() ->> 'email')
    and status = 'pending' and decided_at is null and decided_by is null
    and not is_member()
  );
create policy access_requests_resend on access_requests for update
  using (email = lower(auth.jwt() ->> 'email') and status <> 'pending' and not is_member())
  with check (
    email = lower(auth.jwt() ->> 'email')
    and status = 'pending' and decided_at is null and decided_by is null
  );

create or replace function approve_access_request(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare r access_requests;
begin
  if not is_admin() then raise exception '承認できるのは管理者だけ'; end if;
  select * into r from access_requests where id = p_id for update;
  if not found then raise exception 'リクエストが見つからない'; end if;
  insert into members (email, display_name, role) values (r.email, r.display_name, 'member')
  on conflict (email) do update set active = true;
  update access_requests set status = 'approved', decided_at = now(), decided_by = current_member_id() where id = p_id;
end $$;

create or replace function reject_access_request(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception '見送りにできるのは管理者だけ'; end if;
  update access_requests set status = 'rejected', decided_at = now(), decided_by = current_member_id()
   where id = p_id and status = 'pending';
  if not found then raise exception '承認待ちのリクエストが見つからない'; end if;
end $$;

revoke execute on function approve_access_request(bigint) from public, anon;
revoke execute on function reject_access_request(bigint)  from public, anon;
grant  execute on function approve_access_request(bigint) to authenticated;
grant  execute on function reject_access_request(bigint)  to authenticated;
