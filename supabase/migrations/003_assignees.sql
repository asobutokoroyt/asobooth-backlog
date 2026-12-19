-- 003 担当者を色つき・複数選択に(2026-12-19)
-- 002 まで流したDBに、これを1回だけ流す。

create table assignees (
  id              bigint generated always as identity primary key,
  name            text not null unique check (length(name) between 1 and 20),
  color           text not null check (color ~ '^#[0-9A-Fa-f]{6}$'),
  sort_order      int not null default 0,
  member_id       uuid references members(id),
  discord_user_id text check (discord_user_id ~ '^[0-9]{17,20}$'),
  active          boolean not null default true,
  created_at      timestamptz not null default now()
);

insert into assignees (name, color, sort_order) values
  ('ファジくぼ', '#20A4F3', 1),
  ('ぷろちる',   '#FF3C9E', 2),
  ('木炭',       '#FF8A1F', 3),
  ('ありー',     '#9B5CFF', 4),
  ('秋雨夏',     '#86D63A', 5),
  ('しの',       '#FFD93D', 6),
  ('月津',       '#14D9A8', 7);

alter table assignees enable row level security;
revoke all on assignees from anon;
create policy assignees_select on assignees for select using (is_member());
create policy assignees_admin  on assignees for all using (is_admin()) with check (is_admin());

alter table issues add column assignee_ids bigint[] not null default '{}';
alter table issues add column assign_all   boolean  not null default false;
create index on issues using gin (assignee_ids);

create or replace function check_assignees() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.assignee_ids := coalesce((select array_agg(distinct x order by x) from unnest(new.assignee_ids) x), '{}');
  if exists (select 1 from unnest(new.assignee_ids) x where not exists (select 1 from assignees a where a.id = x)) then
    raise exception '担当者が見つからない';
  end if;
  return new;
end $$;
create trigger issues_check_assignees before insert or update of assignee_ids on issues
  for each row execute function check_assignees();

drop policy issues_update on issues;
create policy issues_update on issues for update using (is_member());

create or replace function guard_issue_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.role() = 'service_role' or is_admin() then
    return new;
  end if;
  if new.board_id <> old.board_id
     or new.requester_id is distinct from old.requester_id
     or new.created_by <> old.created_by then
    raise exception 'この項目は管理者だけが変えられます';
  end if;
  if new.status <> old.status
     and (old.status in ('requested', 'rejected') or new.status in ('requested', 'rejected')) then
    raise exception '承認・見送りは管理者だけが動かせます';
  end if;
  return new;
end $$;

drop view due_soon_issues;
create view due_soon_issues with (security_invoker = true) as
with t as (
  select
    i.*,
    b.slug as board_slug,
    b.name as board_name,
    b.notify_days_before,
    b.notify_after_due,
    i.due_date - (now() at time zone 'Asia/Tokyo')::date as days_left
  from issues i
  join boards b on b.id = i.board_id
  where i.due_date is not null
    and i.status not in ('done', 'rejected', 'on_hold', 'requested')
)
select
  t.id as issue_id, t.board_slug, t.board_name, t.title, t.due_date, t.days_left,
  t.assign_all,
  (select string_agg(a.name, '・' order by a.sort_order) from assignees a
    where a.active and (t.assign_all or a.id = any (t.assignee_ids))) as assignee_names,
  (select array_agg(a.discord_user_id order by a.sort_order) from assignees a
    where a.active and a.discord_user_id is not null and (t.assign_all or a.id = any (t.assignee_ids))) as discord_user_ids,
  case when t.days_left >= 1 then 'countdown' else 'overdue' end as kind,
  nt.template
from t
left join notify_templates nt on nt.days_left = case when t.days_left >= 1 then t.days_left else -1 end
where t.days_left <= t.notify_days_before
  and (t.days_left >= 1 or t.notify_after_due)
  and not exists (
    select 1 from notification_log n
     where n.issue_id = t.id and n.due_date = t.due_date and n.days_left = t.days_left
       and n.sent_at >= now() - interval '20 hours'
  );

drop function ai_add_issue(text, text, text, text, text, date, date);
create or replace function ai_add_issue(
  p_actor text, p_board text, p_title text, p_body text default '',
  p_assignee_names text[] default '{}', p_due date default null
) returns bigint
language plpgsql security definer set search_path = public as $$
declare new_id bigint;
begin
  if p_actor not in ('claude', 'chatgpt') then raise exception 'p_actor は claude か chatgpt'; end if;
  perform set_config('app.actor', p_actor, true);
  insert into issues (board_id, title, body, assignee_ids, assign_all, due_date, created_by)
  values (
    (select id from boards where slug = p_board),
    p_title, p_body,
    coalesce((select array_agg(id) from assignees where name = any (p_assignee_names) and name <> '全員'), '{}'),
    '全員' = any (p_assignee_names),
    p_due, p_actor::actor_kind
  )
  returning id into new_id;
  return new_id;
end $$;
revoke execute on function ai_add_issue(text, text, text, text, text[], date) from public, anon, authenticated;
grant  execute on function ai_add_issue(text, text, text, text, text[], date) to service_role;

create or replace function approve_access_request(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare r access_requests;
begin
  if not is_admin() then raise exception '承認できるのは管理者だけ'; end if;
  select * into r from access_requests where id = p_id and status = 'pending' for update;
  if not found then raise exception '承認待ちのリクエストが見つからない'; end if;
  insert into members (email, display_name, role) values (r.email, r.display_name, 'member')
  on conflict (email) do update set active = true;
  update access_requests set status = 'approved', decided_at = now(), decided_by = current_member_id() where id = p_id;
end $$;
