-- 006 Discord期限通知に使う Supabase Cron と HTTP リクエスト。
create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net;
