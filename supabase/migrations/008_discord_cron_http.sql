-- 008 呼び出し用シークレットをキューに保存せず、Cron から HTTPS で送る。
create schema if not exists backlog_cron;
revoke all on schema backlog_cron from public, anon, authenticated;
create extension if not exists http with schema backlog_cron;
