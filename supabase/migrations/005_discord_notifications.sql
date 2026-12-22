-- 005 Discord期限通知の送信枠と送信確認。
alter table public.notification_log
  add column claimed_at timestamptz,
  alter column sent_at drop not null;
alter table public.notification_log alter column claimed_at set default now();

-- 送信中・送信済みを対象から外す。未確認の送信枠も二重送信を防ぐ。
create or replace view public.due_soon_issues with (security_invoker = true) as
with t as (
  select
    i.*,
    b.slug as board_slug,
    b.name as board_name,
    b.notify_days_before,
    b.notify_after_due,
    i.due_date - (now() at time zone 'Asia/Tokyo')::date as days_left
  from public.issues i
  join public.boards b on b.id = i.board_id
  where i.due_date is not null
    and i.status not in ('done', 'rejected', 'on_hold', 'requested')
)
select
  t.id as issue_id, t.board_slug, t.board_name, t.title, t.due_date, t.days_left,
  t.assign_all,
  (select string_agg(a.name, '・' order by a.sort_order) from public.assignees a
    where a.active and (t.assign_all or a.id = any (t.assignee_ids))) as assignee_names,
  (select array_agg(a.discord_user_id order by a.sort_order) from public.assignees a
    where a.active and a.discord_user_id is not null and (t.assign_all or a.id = any (t.assignee_ids))) as discord_user_ids,
  case when t.days_left >= 1 then 'countdown' else 'overdue' end as kind,
  nt.template
from t
left join public.notify_templates nt on nt.days_left = case when t.days_left >= 1 then t.days_left else -1 end
where t.days_left <= t.notify_days_before
  and (t.days_left >= 1 or t.notify_after_due)
  and not exists (
    select 1 from public.notification_log n
     where n.issue_id = t.id and n.due_date = t.due_date and n.days_left = t.days_left
       and n.kind = case when t.days_left >= 1 then 'countdown' else 'overdue' end
  );

grant select on public.due_soon_issues to service_role;
grant select, insert, update, delete on public.notification_log to service_role;
