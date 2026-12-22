-- 007 定期実行の認証ヘッダーを含む pg_net のキューをアプリ利用者から保護する。
revoke usage on schema net from public, anon, authenticated;
revoke all on table net.http_request_queue, net._http_response from public, anon, authenticated;
