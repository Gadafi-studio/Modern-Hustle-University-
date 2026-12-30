-- Prevent authenticated users from elevating their profile role or changing
-- server-managed progress fields. The website profile editor only writes these
-- self-service fields: username, full_name, bio, avatar_url.
revoke update on table public.profiles from anon, authenticated;
grant update (username, full_name, bio, avatar_url) on table public.profiles to authenticated;
