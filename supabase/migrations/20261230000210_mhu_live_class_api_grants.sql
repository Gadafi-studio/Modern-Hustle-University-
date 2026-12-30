-- Restrict the client Data API privileges for Discord-first live classes.
-- RLS policies then control which authenticated rows can be read or changed.
revoke all on table public.live_sessions from anon, authenticated;
grant select, insert, update, delete on table public.live_sessions to authenticated;

revoke all on table public.live_class_publications from anon, authenticated;
grant select, insert, update, delete on table public.live_class_publications to authenticated;
