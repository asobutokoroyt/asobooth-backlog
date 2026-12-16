# 進み具合メモ(Claude / ChatGPT 引き継ぎ用)

最終更新: 2026-12-16 Claude

## できていること
- 設計(docs/design.md)と DB のたたき台(supabase/schema.sql)。まだ Supabase に流していない
- 画面: Googleログイン、許可リスト外は「まだ許可されていません」、ボード切替、3タブ、詳細(承認・ステータス・担当・期限・制作物・スレッド・変更記録)
- config.js が空欄のときは「設定待ち」を表示

## まだのこと
- Supabase プロジェクト作成と schema.sql の実行(SQL は構文チェック未実施)
- config.js に URL と anon キーを入れる
- ブラウザでの動作確認(ログイン〜起票〜承認〜ガント)
- AI用の中継口(Edge Function)。DB側の関数 ai_* は schema.sql にある
- Discord 期限通知(しのさん担当)

## 未決(仮の値で作ってある。boards テーブルの値を変えるだけで切り替わる)
- 見送り: reject_mode = 'any'(管理者1人の見送りで確定)。'all' にすると全員の見送りで確定
- 期限後の通知: notify_after_due = false(残り1日で終わり)。true で期限後も毎日

## ルール
- APIキー・パスワード・Webhook URL はリポジトリにもチャットにも貼らない
- 消す・上書きの前はコミット。仕様を変えたら docs/design.md とこのメモも更新
