# 引き継ぎメモ(ChatGPT・Claude 共通)

このリポジトリで作業するAIは、最初にこのファイルを読む。CLAUDE.md はここを指しているだけ。
最終更新: 2026-12-19(Claude)

## これは何
あそぶーすのバックログ。宿題管理と制作管理の2ボードを同じ画面で切り替える。
- 画面: GitHub Pages(index.html / app.js / config.js)。公開リポジトリ
- データ・ログイン: Supabase(Googleログイン)。中身はログインした許可メンバーしか読めない(RLS)
- 設計の全体: docs/design.md / DB: supabase/schema.sql と supabase/migrations/

## 今の状態
- Supabase プロジェクト作成済み。schema.sql・002・003・004 まで流してある(004 は 2026-12-19 に Claude が Supabase コネクタで実行)
- メンバー追加はリクエスト承認式。入りたい人がログインして「アクセスをリクエスト」、管理者がサイトで承認。SQL不要
- 管理者は秋雨夏・しの(members.role = admin)
- 担当者はログインと別の表(assignees)。ファジくぼ・ぷろちる・木炭・ありー・秋雨夏・しの・月津の7人+「全員」から複数選べる。名前は各自のカラーで色付け。色は管理者が画面の「担当者の色」で変えられる
- 日付は期限だけ(開始日の入力はやめた)。企画は4桁IDではなく企画名を自由記入(kikaku_name)
- 旧列 start_date / assignee_id / kikaku_id は残っているが使わない
- ガントは「登録日〜期限」のバーと期限の◆
- ボードごとに見た目を変えている(配置は同じ): 宿題管理=明るいノート調(緑)、制作管理=暗いスタジオ調(ピンク〜オレンジ)。body の data-board で切り替え、色は index.html の CSS 変数

## 決まっていること(秋雨さん 2026-12-19)
- 制作ボードの承認は「承認待ち → 未着手」に進むだけ。AIは自動では動き出さない。作業は担当が手で「進行中」にする。当面この手動運用
- 未決(仮の値で作ってある): 見送りは1人で確定(boards.reject_mode='any')、期限後の通知はしない(boards.notify_after_due=false)

## AIの入口(まだ作っていない)
- 将来の案: 承認された要望をAIが拾いにいく入口。Supabase の Edge Function を中継口にして、DBの ai_* 関数だけを呼ぶ
- ai_* 関数は schema.sql にある(一覧取得・追加・進行中/確認待ちにする・スレッドに書く・制作物URLを足す)
- AIにできないこと: 承認、見送り、完了(公開)、削除。中継口ができても同じ

## ルール
- 秘密を置かない: service_role キー、Discord の Webhook URL、AI用トークン、パスワードはリポジトリにもチャットにも貼らない。config.js に入れてよいのは Supabase の URL と publishable(anon)キーだけ
- 本物のイシューの中身やメンバーのメールをリポジトリに書かない
- DBを変えるときは supabase/migrations/ に番号つきで足し、schema.sql にも同じ内容を入れる
- マイグレーションは Claude が Supabase コネクタで流す(秋雨さん 2026-12-19「一回一回手で動かすのは違う」)。人が SQL Editor に貼る運用はしない
- 消す・上書きの前はコミット。仕様を変えたら docs/design.md とこのファイルも更新

## まだのこと
- ブラウザで通しの確認(ログイン〜リクエスト〜承認〜起票〜ガント)、スマホとPCで2ボードのテーマを見る
- AI用の中継口(上の将来案)
- Discord 期限通知(しのさん担当。docs/design.md 8章、due_soon_issues ビュー)
