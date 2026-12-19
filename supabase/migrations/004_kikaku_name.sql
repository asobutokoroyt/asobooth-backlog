-- 004 企画IDをやめて企画名(自由記入)に(2026-12-19)
-- 003 まで流したDBに、これを1回だけ流す。kikaku_id 列は残すが使わない(入っていた値は企画名に写す)。

alter table issues add column kikaku_name text check (length(kikaku_name) <= 100);
update issues set kikaku_name = kikaku_id where kikaku_id is not null and kikaku_name is null;

-- 通知用ビューを作り直す(issues の列が増えたので、中身は003と同じ)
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

drop function ai_add_issue(text, text, text, text, text[], date);
create or replace function ai_add_issue(
  p_actor text, p_board text, p_title text, p_body text default '',
  p_assignee_names text[] default '{}', p_due date default null, p_kikaku_name text default null
) returns bigint
language plpgsql security definer set search_path = public as $$
declare new_id bigint;
begin
  if p_actor not in ('claude', 'chatgpt') then raise exception 'p_actor は claude か chatgpt'; end if;
  perform set_config('app.actor', p_actor, true);
  insert into issues (board_id, title, body, assignee_ids, assign_all, due_date, kikaku_name, created_by)
  values (
    (select id from boards where slug = p_board),
    p_title, p_body,
    coalesce((select array_agg(id) from assignees where name = any (p_assignee_names) and name <> '全員'), '{}'),
    '全員' = any (p_assignee_names),
    p_due, nullif(trim(p_kikaku_name), ''), p_actor::actor_kind
  )
  returning id into new_id;
  return new_id;
end $$;
revoke execute on function ai_add_issue(text, text, text, text, text[], date, text) from public, anon, authenticated;
grant  execute on function ai_add_issue(text, text, text, text, text[], date, text) to service_role;
