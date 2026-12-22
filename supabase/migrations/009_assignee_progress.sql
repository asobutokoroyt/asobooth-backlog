-- 009 担当者ごとのステータス(2026-12-22)
-- 足すだけ。今ある表・データ・ビュー・関数は変えない。
-- (005〜008 は Discord 通知。本番DBに直接入っていて、このフォルダにはまだ無い)
-- 行が無い担当者は「未着手」として扱うので、今あるイシューへのデータ追加は要らない。

create table assignee_progress (
  issue_id    bigint not null references issues(id) on delete cascade,
  assignee_id bigint not null references assignees(id) on delete cascade,
  status      issue_status not null default 'todo'
              check (status in ('todo', 'in_progress', 'review', 'done', 'on_hold')),
  updated_by  text not null default '',          -- 変えた人の名前(自動で入る)
  updated_at  timestamptz not null default now(), -- 変えた日時(自動で入る)
  primary key (issue_id, assignee_id)
);

-- そのイシューの担当者だけ・承認後だけ書ける。変えた人と日時は画面の値を信じずここで入れる
create or replace function check_assignee_progress() returns trigger
language plpgsql security definer set search_path = public as $$
declare i issues;
begin
  select * into i from issues where id = new.issue_id;
  if not found or not (i.assign_all or new.assignee_id = any (i.assignee_ids)) then
    raise exception 'この人はこのイシューの担当ではありません';
  end if;
  if i.status in ('requested', 'rejected') then
    raise exception '承認待ち・見送りのイシューでは担当者ごとのステータスを変えられません';
  end if;
  new.updated_by := coalesce((select display_name from members where id = current_member_id()), 'system');
  new.updated_at := now();
  return new;
end $$;
create trigger assignee_progress_check before insert or update on assignee_progress
  for each row execute function check_assignee_progress();

alter table assignee_progress enable row level security;
revoke all on assignee_progress from anon, authenticated;
grant select, insert, update on assignee_progress to authenticated;
create policy assignee_progress_select on assignee_progress for select using (is_member());
create policy assignee_progress_insert on assignee_progress for insert with check (is_member());
create policy assignee_progress_update on assignee_progress for update using (is_member()) with check (is_member());
