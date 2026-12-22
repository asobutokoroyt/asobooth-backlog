-- 010 タスクの取り消し(2026-12-22)
-- issues に列を2つ足す。今ある行はどれも「取り消していない」のまま。
-- due_soon_issues(Discord通知)と ai_list_open(AI用の一覧)は、取り消したものを外す条件を1つ足すだけ。

alter table issues
  add column canceled_at timestamptz, -- 取り消した日時。空なら取り消していない
  add column canceled_by text;        -- 取り消した人の名前

-- 取り消し = canceled_at に日時を入れる / 元に戻す = null にする。行は消さない。
-- 取り消せるのは立てた本人と管理者、戻せるのは管理者だけ。日時と名前は画面の値を信じずここで入れる。
-- AI用の入口(service_role)からは取り消せない。auth.role() が空なのは SQL を直接流したとき(運用作業)だけ
create or replace function guard_issue_cancel() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.canceled_at := null;
    new.canceled_by := null;
    return new;
  end if;
  if old.canceled_at is null and new.canceled_at is null then
    new.canceled_by := null;
    return new;
  end if;
  if old.canceled_at is not null and new.canceled_at is not null then
    raise exception 'このタスクは取り消されています。変えるときは管理者が元に戻してください';
  end if;
  if new.canceled_at is not null then
    if not (is_admin() or coalesce(old.requester_id = current_member_id(), false) or auth.role() is null) then
      raise exception '取り消せるのは立てた本人と管理者だけです';
    end if;
    new.canceled_at := now();
    new.canceled_by := coalesce(
      nullif(current_setting('app.actor', true), ''),
      (select display_name from members where id = current_member_id()),
      'system'
    );
  else
    if not (is_admin() or auth.role() is null) then
      raise exception '元に戻せるのは管理者だけです';
    end if;
    new.canceled_by := null;
  end if;
  return new;
end $$;
create trigger issues_cancel before insert or update on issues
  for each row execute function guard_issue_cancel();

-- 005 と同じ内容に、canceled_at の条件だけ足した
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
    and i.canceled_at is null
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

create or replace function ai_list_open(p_board text default null)
returns setof issues
language sql stable security definer set search_path = public as $$
  select i.* from issues i join boards b on b.id = i.board_id
   where i.status not in ('done', 'rejected')
     and i.canceled_at is null
     and (p_board is null or b.slug = p_board)
   order by i.due_date nulls last, i.id
$$;
