# あそぶーす バックログ 設計

最終更新: 2026-12-19。リポジトリ asobutokoroyt/asobooth-backlog(公開)、画面は GitHub Pages、データとログインは Supabase。今の状態と決まったことの要約は `AGENTS.md`。

変更の流れ:
- 12/16 設計、公開先を GitHub Pages + Supabase に決定(秋雨さん)
- 12/19 Supabase 作成、メンバー追加をリクエスト承認式に(002)
- 12/19 担当者を7人+全員から色つき・複数選択に、開始日をなくして期限だけに、見た目をスマホ・PC両対応に(003)
- 12/19 企画IDをやめて企画名の自由記入に(004)

---

## 1. ひとことで
- **同じ作りのボードを2つ**持つ1つのアプリ。
  - **宿題管理**: システム担当向け。「〇〇の宿題 to 誰々」。担当者と期限つき。承認なしですぐ動く。
  - **制作管理**: メンバーからの要望 → 秋雨さん・しのさん2人の承認 → 制作 → 公開。
- タブは3つ: **① イシューを立てる / ② イシュー一覧 / ③ ガントチャート**。上でボード(宿題 / 制作)を切り替える。
- データとログインはSupabase(Googleログイン)。画面は **公開リポジトリ + GitHub Pages** で出す(秋雨さん決定、7章)。コードは見られてOK、中身(イシューやスレッド)はログインした許可メンバーしか読めない。
- 期限が近い宿題は、担当者を @メンションして **Discordに7日前から毎日カウントダウン**(作るのは志野さん。つなぎ目は設計に入れてある)。

## 2. 画面
| タブ | 中身 |
|---|---|
| ① イシューを立てる | タイトル、内容、担当者(7人+全員から複数、必須)、期限、優先度、企画名(自由記入・任意)。開始日はなし |
| ② イシュー一覧 | ステータスごとの列で並ぶボード表示(リスト表示に切替可)。カードにタイトル・担当・期限・残り日数。制作ボードは承認マーク2つ(秋雨・しの) |
| ③ ガントチャート | 登録日〜期限を横棒、期限に◆。期限の近い順。今日の線と、期限切れは赤。スマホは横スクロール |
| 詳細(一覧から開く) | 内容、ステータス変更、承認ボタン(管理者だけ)、**スレッド(チャット)**、**制作物が見られる場所**(プレビューURL・リポジトリ・動画のリンク)、変更の記録 |
| メンバー管理(管理者だけ) | 許可するGoogleメールの追加、DiscordのユーザーID |

## 3. ステータスの流れ
| ステータス | 宿題ボード | 制作ボード |
|---|---|---|
| 承認待ち `requested` | 使わない | 作った直後。2人が承認すると次へ |
| 未着手 `todo` | 作った直後 | 承認済み・着手待ち |
| 進行中 `in_progress` | ○ | 制作中 |
| 確認待ち `review` | ○ | 見てもらう段階 |
| 完了 `done` | 完了 | 「公開済み」と表示 |
| 保留 `on_hold` / 見送り `rejected` | ○ | 1人でも見送りを押したら見送り(案・確認したい点) |

- 承認待ち → 未着手 は **管理者全員(今は秋雨さん・しのさん)の承認がそろったとき自動で** 動く。
- 進み具合・担当・期限はログインしたメンバーなら変えられる(担当者はログインと別なので)。承認・見送りは管理者だけ。
- 承認しても AI は自動では動かない。作業は担当が手で「進行中」にする(秋雨さん 12/19、当面この手動運用)。
- 変わった記録は `status_history` に自動で残る(誰が・いつ)。

## 4. テーブル(Supabase)
| テーブル | 役割 | 主な列 |
|---|---|---|
| `members` | メンバー兼ログインの許可リスト | email, display_name, role(admin/member), **discord_user_id**, active |
| `boards` | 宿題 / 制作 の2つ | slug, name, requires_approval, **notify_days_before(7)** |
| `issues` | イシュー本体 | board_id, title, body, status, priority, requester_id, **assignee_ids(複数), assign_all(全員), due_date**, kikaku_name(企画名・自由記入), created_by(human/claude/chatgpt)。assignee_id・start_date・kikaku_id は旧列で使わない |
| `assignees` | 担当者(ログインとは別) | name, color(#RRGGBB), sort_order, member_id(任意。ログインとのひも付け), discord_user_id, active |
| `approvals` | 承認 | issue_id, approver_id, decision(approve/reject) |
| `comments` | スレッド | issue_id, author_id, author_kind, body |
| `deliverables` | 制作物の場所 | issue_id, label, url(https だけ), kind |
| `status_history` | ステータスの記録 | from, to, changed_by, changed_at |
| `notification_log` | 通知を送った記録(二重送信よけ) | issue_id, days_left, due_date, sent_at |
| `notify_templates` | 通知の文面(残り日数ごと) | days_left, template |
| `access_requests` | 参加のリクエスト | email(ログイン中のGoogleメール), display_name, message, status(pending/approved/rejected), decided_at, decided_by |

### 行ごとの権限(RLS)の方針
- `members` に載っていて active な人だけが **何でも読める**。載っていない人は、ログインできても何も見えない。
- イシューを立てるのはメンバー全員。中身を直せるのは出した人・担当者・管理者。消すのは管理者だけ。
- 承認は管理者が自分の名前でだけ押せる。
- スレッドはメンバー全員が書ける。消せるのは書いた本人と管理者。
- 通知の文面は管理者が直せる(コードを触らずに文面だけ変えられる)。

## 5. ログインとメンバーの追加(リクエスト承認式、12/19 秋雨さん決定)
Googleスプレッドシートの「アクセス権をリクエスト」と同じ流れ。メンバーを足すのにSQLは要らない。
1. Supabase の Auth で Google ログインをオンにする(共有アカウントのGoogle Cloudで OAuth クライアントを作る)。
2. 最初の管理者2人(秋雨さん・しのさん)だけは、SQL Editor で `members` に role=admin で入れる。
3. メンバー候補は、サイトにGoogleでログイン → 表示名とひとことを書いて「アクセスをリクエスト」。画面は「リクエスト中」になる。
4. 管理者には上に「参加リクエスト N件」ボタンが出る。押すと一覧で、承認か見送りを押すだけ。
   - 承認すると `members` に role=member で入る(前にいた人は active に戻るだけで、役割は変わらない)。
   - 見送られた人や、メンバーから外れた人は、もう一度リクエストを出せる。
5. 守り:
   - RLS: メンバーでない人に見えるのは自分のリクエスト1件だけ。ログインしていない人は何も読めない。
   - リクエストで出せるのは自分のログイン中のメールだけ。状態を自分で「承認」にはできない。
   - 承認・見送りは管理者だけが呼べる関数(`approve_access_request` / `reject_access_request`)。
   - Supabaseの「Before User Created」フックは使わない(使うとリクエストする人がログインできなくなる)。
6. ログイン後の戻り先: Supabase の「Authentication → URL Configuration」の Site URL と Redirect URLs に **GitHub Pages のURL**(例 `https://asobutokoroyt.github.io/asobooth-backlog/`、リポジトリ名が決まったら確定)を入れる。Google Cloud 側の「承認済みのリダイレクトURI」に入れるのは GitHub Pages ではなく **Supabase のコールバックURL**(`https://<プロジェクトID>.supabase.co/auth/v1/callback`)。
7. 鍵の置き場所は7章のとおり。

## 6. AI(Claude・ChatGPT)が書き込む方法
- Supabase公式のMCP(AI用の接続口)は、**開発者と同じ全部の権限で動き、テーブルごとに絞れない**(Supabaseのドキュメントより)。データに紛れた指示でAIが危ない操作をする恐れもあるので、ふだんの書き込みには使わない。秋雨さんが作るときに読み取り専用で使うのはアリ。
- かわりに **AI専用の小さな入口** を作る:
  - DB側に AI用の関数を5つだけ用意(`schema.sql` 7章)。
    - `ai_list_open` 開いているイシューを取る(毎回これを最初に呼ぶ=Supabaseが止まらない運用にもなる)
    - `ai_add_issue` イシューを追加
    - `ai_set_progress` 進行中・確認待ちにする(メモつき)
    - `ai_post_comment` スレッドに書く
    - `ai_add_deliverable` 制作物のURLを足す
  - **AIにできないこと: 承認、見送り、完了(公開)、削除。**
  - この関数を呼ぶのは Supabase の Edge Function に置く小さな中継口だけ。ClaudeとChatGPTはそこをコネクターとして登録する。中継口の合言葉(トークン)はAIごとに別にして、Supabaseのシークレットとコネクターの設定にだけ置く。
- ChatGPT側でカスタムコネクターから書き込みができるかは、しのさんのChatGPTのプランで要確認。

## 7. 画面の公開先: 公開リポジトリ + GitHub Pages(秋雨さん決定 12/16)
- 画面のコードは公開リポジトリに置いて、GitHub Pages で出す。無料。
- 秋雨さんの考え: コードや素材は見られてもいい。**中身(書いてあること)が外に漏れるのは嫌**。なので中身はリポジトリに置かず、全部 Supabase に置いて、ログインした許可メンバーしか読めないようにする。

### 中身を守るしくみ
- **全テーブルで RLS をオン**。読めるのは「ログイン済み かつ `members` に載っていて active な人」だけ。ログインしていない人(anon)は **どのテーブルも1行も読めない**。`schema.sql` では念のため anon からテーブルの権限も外してある。
- 通知用のビューも RLS がそのまま効く形(security_invoker)。
- AI用の関数は service_role だけが呼べる。画面からもログインしていない人からも呼べない。

### 公開リポジトリに入れていいもの・ダメなもの
| 入れていい | 絶対に入れない |
|---|---|
| Supabase のプロジェクトURL | **service_role キー**(全部の権限がある鍵) |
| anon キー(新しい名前では publishable key)。RLSが守る前提の公開用の鍵 | **Discord の Webhook URL** |
| `schema.sql`(メールアドレスは書かない) | AI用の中継口の合言葉(トークン) |
| 画面のコード・素材 | 本物のイシューの中身、スクショ、メンバーのメール一覧 |

- 入れない物の置き場所: Supabase の Edge Function の Secrets(通知・AIの中継口が使う)。GitHub Actions を使うなら GitHub の Secrets。
- `.env` は `.gitignore` に入れる。GitHub の秘密の検出(secret scanning / push protection)もオンにしておく。
- もし service_role キーを誤って push したら、消すだけでは足りない(履歴に残る)。すぐ Supabase で鍵を作り直す。

### 連携ルールとの関係
- 連携ルール案のリポジトリ方針は「非公開」寄りだったので、「バックログの画面リポジトリは公開。データはSupabaseで守る」を書き足す案。

## 8. Discord通知(志野さんに作ってもらう部分)
### 仕様(秋雨さんの話)
- 期限の **7日前から1日前まで毎日**、担当者を @メンションして「残り何日」を出す。
- 文面は、余裕のある7日前はゆるく、残りが減るほど派手に。**残り1日は督促状レベル**。

### つなぎ目(作っておくもの)
- `due_soon_issues` ビュー: 「今日送るべき通知」を1行ずつ返す。日付は日本時間で計算。担当者名・`discord_user_id`・残り日数・その日の文面テンプレがそろっている。
- `notification_log`: 送ったら1行入れる。同じイシュー・同じ残り日数は2回送らない。期限を変えたらまた送れる。
- `notify_templates`: 文面。差し込みは `{mention}` `{title}` `{due}` `{days}` `{board}` `{url}`。`{mention}` は `<@数字のユーザーID>` に置き換える(名前ではメンションにならない)。
- `assignees.discord_user_id`: Discordの開発者モードで「ユーザーIDをコピー」した数字。ビューは担当者全員分を `discord_user_ids`(配列)で返すので、1通にまとめてメンションする。「全員」のときは使っている担当者全員。

### 志野さんが作るところ(案)
1. Edge Function(例 `notify-discord`)を作る: `due_soon_issues` を読む → Discord Webhook に送る → `notification_log` に書く。
2. 毎朝決まった時間(例 9時)に動かす。Supabase Cron か GitHub Actions の定期実行。毎日DBにさわるので、Supabaseが1週間で止まる問題の保険にもなる。
3. Webhook URLは Supabase のシークレットに置く(テーブルやリポジトリに書かない)。

### 文面テンプレ案(7段階)
| 残り | 文面 |
|---|---|
| 7日 | {mention} 「{title}」の期限まであと7日だよ〜。まだまだ余裕!頭の片すみにどうぞ ☕ (期限 {due}) |
| 6日 | {mention} 「{title}」、あと6日。そろそろ手をつけてもいい頃かも? 🌱 |
| 5日 | {mention} 📌 「{title}」あと5日! 半分きたよ。進み具合どう? |
| 4日 | {mention} ⏰ 「{title}」残り4日!! そろそろ本気出していこう 💪 |
| 3日 | {mention} 🔥🔥 「{title}」残り3日!!! 間に合う?ヤバそうなら今のうちに相談して! |
| 2日 | {mention} 🚨🚨🚨 【警報】「{title}」残り2日!!! 🚨🚨🚨 今日やらないと明日の自分が泣くよ!! |
| 1日 | 下の督促状 |

```
{mention}
📢📢📢 ━━━━━━━━━━━━━━━━
　　　　　【 督 促 状 】
━━━━━━━━━━━━━━━━ 📢📢📢
🔥🔥 「{title}」 期限は【明日 {due}】!!! 🔥🔥
残り【1日】!!! さっさと出せーーーッ!!! 💢💢💢
⚠️ 出したらボードで「確認待ち」にしてね ⚠️
```
- 制作ボードも同じ仕組みで通知できる(`boards.notify_days_before` でボードごとに日数を変えられる)。期限を過ぎた後も出すかは未定(ビューの1行を外せば出せる)。

## 9. 作る順番(秋雨さんのOKのあと)
1. リポジトリ名を決めて共有GitHubに作る(公開。候補 asobooth-backlog)。
2. Supabaseで `schema.sql` を流す → 管理者2人をメンバーに入れる。ほかのメンバーはサイトからリクエストして承認。
3. Google ログインの設定。
4. 画面(①〜③と詳細)を作って GitHub Pages に出す。Supabase の戻り先URLを設定。ログインしていない状態で何も読めないことを確かめる。
5. AI用の中継口を作って Claude・ChatGPT に登録。
6. 志野さんに Discord 通知を渡す(この文書の8章)。

## 10. 決めてほしいこと(仮の値で作ってある。boards テーブルの reject_mode と notify_after_due を変えるだけで切り替わる)
1. 制作ボードで、**2人のうち1人が「見送り」を押したらすぐ見送り**にしていい?(案はそうしてある)
2. 宿題ボードで、**期限を過ぎた後も毎日通知**を続ける?(今の案は残り1日で終わり)
