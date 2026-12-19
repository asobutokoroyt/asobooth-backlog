# 進み具合メモ(Claude / ChatGPT 引き継ぎ用)

最終更新: 2026-12-19 Claude

## できていること
- 設計(docs/design.md)と DB(supabase/schema.sql)。Supabase プロジェクト作成済み、schema.sql は 12/19 に流した
- 12/19: メンバー追加を「アクセスのリクエスト → 管理者がサイトで承認」に変更(supabase/migrations/002_access_requests.sql)。ローカルのPostgresで、今のDB+002・新規作成の両方を流して動作を確認済み
- 画面: Googleログイン、許可リスト外はリクエスト画面(出したら「リクエスト中」)、管理者に「参加リクエスト N件」と承認・見送り、ボード切替、3タブ、詳細(承認・ステータス・担当・期限・制作物・スレッド・変更記録)
- config.js が空欄のときは「設定待ち」を表示

## まだのこと
- Supabase の SQL Editor で 002_access_requests.sql を流す
- 管理者2人を members に登録
- Google ログインを有効化、Redirect URLs に GitHub Pages の URL
- config.js に URL と publishable キーを入れて push
- ブラウザでの動作確認(ログイン〜リクエスト〜承認〜起票〜ガント)
- AI用の中継口(Edge Function)。DB側の関数 ai_* は schema.sql にある
- Discord 期限通知(しのさん担当)

## 未決(仮の値で作ってある。boards テーブルの値を変えるだけで切り替わる)
- 見送り: reject_mode = 'any'(管理者1人の見送りで確定)。'all' にすると全員の見送りで確定
- 期限後の通知: notify_after_due = false(残り1日で終わり)。true で期限後も毎日

## ルール
- APIキー・パスワード・Webhook URL はリポジトリにもチャットにも貼らない(publishable キーと URL だけは config.js に入れてよい)
- 消す・上書きの前はコミット。仕様を変えたら docs/design.md とこのメモも更新
- DBの変更は supabase/migrations/ に番号つきで足し、schema.sql にも同じ内容を入れる
