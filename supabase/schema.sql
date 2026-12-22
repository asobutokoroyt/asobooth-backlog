-- あそぶーす バックログ SQLたたき台 v0(2026-12-16)
-- ※まだどこにも実行していない。秋雨さんのOKのあと、Supabaseの「SQL Editor」で上から順に流す想定。
-- ※APIキー・パスワード・DiscordのWebhook URLはこのファイルにもリポジトリにも書かない。
-- ※このファイルは公開リポジトリに置く前提。メールアドレスや本物のデータも書かない。
-- ※ログインしていない人(anon)はどのテーブルも読めない。読めるのは members に載ったログイン済みの人だけ。
-- ※流したあとの変更は supabase/migrations/ の番号順。新しく作るときはこのファイルだけでよい(005までと009・010を反映済み。
--   006〜008 は Discord 通知の拡張機能の設定なので、このファイルのあとに続けて流す)。

-- =========================================================
-- 0. 種類
-- =========================================================
create type issue_status as enum (
  'requested',   -- 承認待ち(制作ボードだけ)
  'todo',        -- 未着手 / 着手待ち
  'in_progress', -- 進行中
  'review',      -- 確認待ち
  'done',        -- 完了(制作ボードでは「公開済み」と表示)
  'on_hold',     -- 保留
  'rejected'     -- 見送り
);
create type actor_kind as enum ('human', 'claude', 'chatgpt');

-- =========================================================
-- 1. メンバー(=ログインの許可リスト)
-- =========================================================
create table members (
  id              uuid primary key default gen_random_uuid(),
  email           text not null unique check (email = lower(email)), -- Googleアカウントのメール
  display_name    text not null,
  role            text not null default 'member' check (role in ('admin', 'member')), -- admin=秋雨さん・しのさん
  discord_user_id text check (discord_user_id ~ '^[0-9]{17,20}$'), -- @メンション用の数字ID(名前ではない)
  active          boolean not null default true,
  created_at      timestamptz not null default now()
);

create or replace function current_member_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from members
  where email = lower(auth.jwt() ->> 'email') and active
$$;

create or replace function is_member() returns boolean
language sql stable security definer set search_path = public as $$
  select current_member_id() is not null
$$;

create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from members
    where email = lower(auth.jwt() ->> 'email') and active and role = 'admin'
  )
$$;

-- =========================================================
-- 2. ボード(宿題管理 / 制作管理 を同じ作りで持つ)
-- =========================================================
create table boards (
  id                 bigint generated always as identity primary key,
  slug               text not null unique,           -- 'homework' / 'production'
  name               text not null,                  -- 画面に出す名前
  requires_approval  boolean not null default false, -- trueなら秋雨さん・しのさん2人の承認で動き出す
  notify_days_before int not null default 7 check (notify_days_before between 0 and 14), -- 期限の何日前から毎日通知するか
  -- 【未決・仮】見送りのルール。'any'=管理者の1人でも見送りで確定 / 'all'=管理者全員が見送りで確定
  reject_mode        text not null default 'any' check (reject_mode in ('any', 'all')),
  -- 【未決・仮】期限を過ぎた後も毎日通知するか(false=残り1日で終わり)
  notify_after_due   boolean not null default false,
  created_at         timestamptz not null default now()
);

insert into boards (slug, name, requires_approval, notify_days_before) values
  ('homework',   '宿題管理', false, 7),
  ('production', '制作管理', true,  7);

-- =========================================================
-- 2b. 担当者(ログインとは別。名前と色。管理者が画面で変えられる)
-- =========================================================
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

-- =========================================================
-- 3. イシュー(依頼・宿題・制作タスク)
-- =========================================================
create table issues (
  id           bigint generated always as identity primary key,
  board_id     bigint not null references boards(id),
  title        text not null check (length(title) between 1 and 120),
  body         text not null default '',
  status       issue_status not null default 'todo',
  priority     text not null default 'mid' check (priority in ('high', 'mid', 'low')),
  requester_id uuid references members(id),   -- 出した人(AIが出したときはnull)
  assignee_id  uuid references members(id),   -- 旧: 使わない(担当は assignee_ids)
  assignee_ids bigint[] not null default '{}', -- 担当者(assignees.id、複数)
  assign_all   boolean not null default false, -- 「全員」
  start_date   date,                          -- 旧: 使わない(期限だけにした)
  due_date     date,                          -- 期限(ガントの終わり・Discord通知に使う)
  kikaku_id    text check (kikaku_id ~ '^[0-9]{4}$'), -- 旧: 使わない(企画名に変えた)
  kikaku_name  text check (length(kikaku_name) <= 100), -- 企画名(自由記入、任意)
  created_by   actor_kind not null default 'human',
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  canceled_at  timestamptz,                   -- 取り消した日時。空なら取り消していない(010)
  canceled_by  text,                          -- 取り消した人の名前(010)
  check (start_date is null or due_date is null or start_date <= due_date)
);
create index on issues (board_id, status);
create index on issues (due_date);
create index on issues using gin (assignee_ids);

-- 承認(制作ボードだけ使う)
create table approvals (
  issue_id    bigint not null references issues(id) on delete cascade,
  approver_id uuid   not null references members(id),
  decision    text   not null check (decision in ('approve', 'reject')),
  note        text,
  created_at  timestamptz not null default now(),
  primary key (issue_id, approver_id)
);

-- スレッド(チャット)
create table comments (
  id          bigint generated always as identity primary key,
  issue_id    bigint not null references issues(id) on delete cascade,
  author_id   uuid references members(id),  -- AIのときはnull
  author_kind actor_kind not null default 'human',
  body        text not null check (length(body) between 1 and 4000),
  created_at  timestamptz not null default now()
);

-- 制作物が見られる場所(プレビューURL・リポジトリ・動画など)
create table deliverables (
  id         bigint generated always as identity primary key,
  issue_id   bigint not null references issues(id) on delete cascade,
  label      text not null,
  url        text not null check (url like 'https://%'),
  kind       text not null default 'preview' check (kind in ('preview', 'repo', 'video', 'doc', 'other')),
  added_by   actor_kind not null default 'human',
  created_at timestamptz not null default now()
);

-- ステータスの変わった記録(自動で書く)
create table status_history (
  id          bigint generated always as identity primary key,
  issue_id    bigint not null references issues(id) on delete cascade,
  from_status issue_status,
  to_status   issue_status not null,
  changed_by  text not null,
  changed_at  timestamptz not null default now()
);

-- 通知を送った記録(Discord通知の二重送信よけ。しのさんの通知処理が書く)
create table notification_log (
  id        bigint generated always as identity primary key,
  issue_id  bigint not null references issues(id) on delete cascade,
  kind      text not null check (kind in ('countdown', 'overdue', 'assigned')),
  days_left int,                 -- 残り何日の通知か(7〜1。過ぎたら0以下)
  due_date  date,                -- 送ったときの期限。期限が変わったらもう一度送れる
  channel   text not null default 'discord',
  sent_at   timestamptz default now(),            -- 送信できた日時
  claimed_at timestamptz default now(),           -- 送信枠を取った日時(005、二重送信よけ)
  unique (issue_id, kind, days_left, due_date)
);

-- 通知の文面(残り日数ごと。コードを触らずに文面だけ直せる)
-- 使える差し込み: {mention} {title} {due} {days} {board} {url}
create table notify_templates (
  days_left int primary key check (days_left between -1 and 7), -- -1 = 期限を過ぎた(使うかは未定)
  template  text not null,
  updated_at timestamptz not null default now()
);

-- =========================================================
-- 4. 自動の処理(トリガー)
-- =========================================================

-- 4-1. 作ったときの最初のステータス(承認が要るボードは「承認待ち」から)
create or replace function set_initial_status() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select requires_approval from boards where id = new.board_id) then
    new.status := 'requested';
  else
    new.status := 'todo';
  end if;
  return new;
end $$;
create trigger issues_initial_status before insert on issues
  for each row execute function set_initial_status();

-- 4-2. 更新日時
create or replace function touch_updated_at() returns trigger
language plpgsql as $$
begin new.updated_at := now(); return new; end $$;
create trigger issues_touch before update on issues
  for each row execute function touch_updated_at();

-- 4-3. メンバーが動かせる範囲のガード(承認・見送りは管理者だけ)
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

create trigger issues_guard before update on issues
  for each row execute function guard_issue_update();

-- 4-3b. 担当者のチェック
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

-- 4-3c. 取り消し(010)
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

-- 4-4. ステータスの記録
create or replace function log_status_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' or new.status <> old.status then
    insert into status_history (issue_id, from_status, to_status, changed_by)
    values (
      new.id,
      case when tg_op = 'UPDATE' then old.status end,
      new.status,
      coalesce(
        nullif(current_setting('app.actor', true), ''),
        (select display_name from members where id = current_member_id()),
        'system'
      )
    );
  end if;
  return new;
end $$;
create trigger issues_status_log after insert or update on issues
  for each row execute function log_status_change();

-- 4-5. 承認がそろったら動き出す / 見送りはボードの reject_mode しだい
--      'any'(仮の初期値)=1人でも見送りで確定、'all'=管理者全員の見送りで確定
create or replace function apply_approvals() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  approved_count int;
  rejected_count int;
  admin_count    int;
  mode           text;
begin
  select b.reject_mode into mode
    from issues i join boards b on b.id = i.board_id where i.id = new.issue_id;
  select count(*) into admin_count from members where role = 'admin' and active;
  select
    count(distinct a.approver_id) filter (where a.decision = 'approve'),
    count(distinct a.approver_id) filter (where a.decision = 'reject')
    into approved_count, rejected_count
    from approvals a join members m on m.id = a.approver_id
   where a.issue_id = new.issue_id and m.role = 'admin' and m.active;

  if (mode = 'any' and rejected_count >= 1) or (mode = 'all' and admin_count > 0 and rejected_count >= admin_count) then
    update issues set status = 'rejected' where id = new.issue_id and status = 'requested';
  elsif admin_count > 0 and approved_count >= admin_count then
    update issues set status = 'todo' where id = new.issue_id and status = 'requested';
  end if;
  return new;
end $$;
create trigger approvals_apply after insert or update on approvals
  for each row execute function apply_approvals();

-- =========================================================
-- 5. 行ごとの権限(RLS)
-- =========================================================
alter table members          enable row level security;
alter table boards           enable row level security;
alter table issues           enable row level security;
alter table approvals        enable row level security;
alter table comments         enable row level security;
alter table deliverables     enable row level security;
alter table status_history   enable row level security;
alter table notification_log enable row level security;

-- ログインしていない人(anon)からはテーブルの権限ごと外す(RLSに加えた二重の守り)
revoke all on all tables    in schema public from anon;
revoke all on all sequences in schema public from anon;
alter default privileges in schema public revoke all on tables    from anon;
alter default privileges in schema public revoke all on sequences from anon;

-- メンバー表: 見るのはメンバー、変えるのは管理者
create policy members_select on members for select using (is_member());
create policy members_admin  on members for all    using (is_admin()) with check (is_admin());

-- ボード: 見るのはメンバー、変えるのは管理者
create policy boards_select on boards for select using (is_member());
create policy boards_admin  on boards for all    using (is_admin()) with check (is_admin());

-- イシュー
create policy issues_select on issues for select using (is_member());
create policy issues_insert on issues for insert
  with check (is_member() and requester_id = current_member_id() and created_by = 'human');
create policy issues_update on issues for update using (is_member());
create policy issues_delete on issues for delete using (is_admin());

-- 承認: 管理者が自分の名前でだけ押せる
create policy approvals_select on approvals for select using (is_member());
create policy approvals_insert on approvals for insert
  with check (is_admin() and approver_id = current_member_id());
create policy approvals_update on approvals for update
  using (is_admin() and approver_id = current_member_id());

-- スレッド
create policy comments_select on comments for select using (is_member());
create policy comments_insert on comments for insert
  with check (is_member() and author_id = current_member_id() and author_kind = 'human');
create policy comments_delete on comments for delete
  using (author_id = current_member_id() or is_admin());

-- 制作物の場所
create policy deliverables_select on deliverables for select using (is_member());
create policy deliverables_insert on deliverables for insert
  with check (is_member() and added_by = 'human');
create policy deliverables_delete on deliverables for delete using (is_admin());

-- 記録は見るだけ(書くのはトリガーと通知処理)
create policy status_history_select   on status_history   for select using (is_member());
create policy notification_log_select on notification_log for select using (is_member());

-- 担当者: 見るのはメンバー、変えるのは管理者
alter table assignees enable row level security;
create policy assignees_select on assignees for select using (is_member());
create policy assignees_admin  on assignees for all using (is_admin()) with check (is_admin());

-- 通知の文面: 見るのはメンバー、直すのは管理者
alter table notify_templates enable row level security;
create policy notify_templates_select on notify_templates for select using (is_member());
create policy notify_templates_admin  on notify_templates for all using (is_admin()) with check (is_admin());

-- =========================================================
-- 6. Discord通知のつなぎ目(しのさん向け)
--    「通知を送るべきイシュー」をこのビューが返す。通知処理はこれを読んで送り、
--    送ったら notification_log に1行入れる。Webhook URLは関数のシークレットに置く。
-- =========================================================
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

grant select on public.due_soon_issues to service_role;
grant select, insert, update, delete on public.notification_log to service_role;

-- 文面の初期値(案)。{mention} は <@数字ID> に置き換えて送る
insert into notify_templates (days_left, template) values
 (7, '{mention} 「{title}」の期限まであと7日だよ〜。まだまだ余裕!頭の片すみにどうぞ ☕ (期限 {due})'),
 (6, '{mention} 「{title}」、あと6日。そろそろ手をつけてもいい頃かも? 🌱'),
 (5, '{mention} 📌 「{title}」あと5日! 半分きたよ。進み具合どう?'),
 (4, '{mention} ⏰ 「{title}」残り4日!! そろそろ本気出していこう 💪'),
 (3, '{mention} 🔥🔥 「{title}」残り3日!!! 間に合う?ヤバそうなら今のうちに相談して!'),
 (2, '{mention} 🚨🚨🚨 【警報】「{title}」残り2日!!! 🚨🚨🚨 今日やらないと明日の自分が泣くよ!!'),
 (1, '{mention}
📢📢📢 ━━━━━━━━━━━━━━━━
　　　　　【 督 促 状 】
━━━━━━━━━━━━━━━━ 📢📢📢
🔥🔥 「{title}」 期限は【明日 {due}】!!! 🔥🔥
残り【1日】!!! さっさと出せーーーッ!!! 💢💢💢
⚠️ 出したらボードで「確認待ち」にしてね ⚠️');

-- =========================================================
-- 7. AI(Claude・ChatGPT)用の入口
--    AIはテーブルを直接さわらず、この関数だけを呼ぶ。
--    呼べるのは service_role だけ(=AI用の小さな中継口が呼ぶ)。メンバーの画面からは呼べない。
--    できないこと: 承認、見送り、完了(公開)、削除。
-- =========================================================
create or replace function ai_list_open(p_board text default null)
returns setof issues
language sql stable security definer set search_path = public as $$
  select i.* from issues i join boards b on b.id = i.board_id
   where i.status not in ('done', 'rejected')
     and i.canceled_at is null
     and (p_board is null or b.slug = p_board)
   order by i.due_date nulls last, i.id
$$;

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

create or replace function ai_set_progress(
  p_actor text, p_issue_id bigint, p_status issue_status, p_note text default null
) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_actor not in ('claude', 'chatgpt') then raise exception 'p_actor は claude か chatgpt'; end if;
  if p_status not in ('in_progress', 'review') then
    raise exception 'AIが動かせるのは 進行中 と 確認待ち だけ';
  end if;
  if (select status from issues where id = p_issue_id) not in ('todo', 'in_progress', 'review') then
    raise exception '承認前・完了・見送り・保留のイシューはAIが動かせない';
  end if;
  perform set_config('app.actor', p_actor, true);
  update issues set status = p_status where id = p_issue_id;
  if p_note is not null then
    insert into comments (issue_id, author_kind, body) values (p_issue_id, p_actor::actor_kind, p_note);
  end if;
end $$;

create or replace function ai_post_comment(p_actor text, p_issue_id bigint, p_body text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_actor not in ('claude', 'chatgpt') then raise exception 'p_actor は claude か chatgpt'; end if;
  insert into comments (issue_id, author_kind, body) values (p_issue_id, p_actor::actor_kind, p_body);
end $$;

create or replace function ai_add_deliverable(
  p_actor text, p_issue_id bigint, p_label text, p_url text, p_kind text default 'preview'
) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_actor not in ('claude', 'chatgpt') then raise exception 'p_actor は claude か chatgpt'; end if;
  insert into deliverables (issue_id, label, url, kind, added_by)
  values (p_issue_id, p_label, p_url, p_kind, p_actor::actor_kind);
end $$;

revoke execute on function ai_list_open(text)                                       from public, anon, authenticated;
revoke execute on function ai_add_issue(text, text, text, text, text[], date, text) from public, anon, authenticated;
revoke execute on function ai_set_progress(text, bigint, issue_status, text)        from public, anon, authenticated;
revoke execute on function ai_post_comment(text, bigint, text)                      from public, anon, authenticated;
revoke execute on function ai_add_deliverable(text, bigint, text, text, text)       from public, anon, authenticated;
grant  execute on function ai_list_open(text)                                       to service_role;
grant  execute on function ai_add_issue(text, text, text, text, text[], date, text) to service_role;
grant  execute on function ai_set_progress(text, bigint, issue_status, text)        to service_role;
grant  execute on function ai_post_comment(text, bigint, text)                      to service_role;
grant  execute on function ai_add_deliverable(text, bigint, text, text, text)       to service_role;

-- =========================================================
-- 8. アクセスのリクエスト(メンバー追加はSQL不要)
--    許可リスト外の人はログイン後に「アクセスをリクエスト」→ 管理者がサイトで承認すると members に入る。
--    Supabaseの「Before User Created」フックは使わない(リクエストする人が登録できなくなるため)。
-- =========================================================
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
  select * into r from access_requests where id = p_id and status = 'pending' for update;
  if not found then raise exception '承認待ちのリクエストが見つからない'; end if;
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

-- =========================================================
-- 9. 担当者ごとのステータス(009)。行が無い担当者は「未着手」
-- =========================================================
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

-- 最初の管理者(メールは作るときに入れる。ここには書かない)
-- insert into members (email, display_name, role) values ('<秋雨さんのGoogleメール>', '秋雨', 'admin');
-- insert into members (email, display_name, role) values ('<しのさんのGoogleメール>', 'しの', 'admin');
