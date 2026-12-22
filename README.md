# あそぶーす バックログ (asobooth-backlog)

あそぶーすのシステム担当用バックログ。宿題管理と制作管理の2ボードを、同じ画面で切り替えて使う。

- 画面: このリポジトリの静的サイト(GitHub Pages)。`index.html` / `app.js` / `config.js`
- データ・ログイン: Supabase(Googleログイン)。中身はログインした許可メンバーしか読めない(RLS)
- タブ: ① イシューを立てる ② 一覧 ③ ガントチャート。カードを押すと詳細・承認・スレッド・制作物
- ステータスはイシュー全体と担当者ごとの2つ。詳細で変えて、下の「保存」を押す
- 間違えて立てたタスクは、詳細の「このタスクを取り消す」で隠せる(立てた本人と管理者)。管理者は一覧の「取り消したタスク」から元に戻せる
- 担当者は7人+「全員」から複数選べて、名前は各自の色。色は管理者が「担当者の色」で変えられる。日付は期限だけ。企画は企画名を自由に書く
- 設計: `docs/design.md` / DB: `supabase/schema.sql` / 引き継ぎメモ(AI共通): `AGENTS.md`

## 動かし方
1. Supabase で `supabase/schema.sql` を SQL Editor で流す
2. `members` に管理者2人(秋雨・しの)を role=admin で入れる(SQLが要るのはここだけ)
3. Supabase Auth で Google を有効化。URL Configuration の Site URL と Redirect URLs に GitHub Pages のURLを入れる
4. `config.js` に Supabase の URL と anon キー(publishable key)を入れる。空欄だと画面は「設定待ち」
5. GitHub Pages を main ブランチのルートで公開

## メンバーの追加(SQL不要)
1. 入りたい人がサイトに Google でログインし、表示名とひとことを書いて「アクセスをリクエスト」
2. 管理者の画面の上に「参加リクエスト N件」が出るので、押して承認か見送り
3. 承認されると次に開いたときから使える

## DBを変えたとき
- 新しく作るときは `supabase/schema.sql` を流す(最新の内容が入っている)。Discord 通知も使うなら続けて 006〜008 を流す
- もう流してあるDBには `supabase/migrations/` の番号のファイルを順に1回ずつ流す

## 秘密の扱い(公開リポジトリ)
- 入れていいのは Supabase の URL と anon キーだけ
- service_role キー、Discord の Webhook URL、AI用トークンは絶対に入れない(Supabase の Secrets へ)
- 本物のイシュー内容やメンバーのメールもリポジトリに書かない

## 担当
- 画面・DB: 秋雨 / Claude
- Discord 期限通知: しの(`docs/design.md` 8章、`due_soon_issues` ビューと `notify_templates` を使う)
