-- MHU Discord-first live classes and class publications
-- Existing live_sessions remains the canonical schedule.

alter table public.live_sessions
  add column if not exists discord_event_url text,
  add column if not exists discord_channel_id text,
  add column if not exists published_at timestamptz;

create table if not exists public.live_class_publications (
  id uuid primary key default gen_random_uuid(),
  live_session_id uuid not null references public.live_sessions(id) on delete cascade,
  title text not null check (length(trim(title)) > 0),
  description text,
  resource_type text not null default 'link'
    check (resource_type in ('recording','slides','notes','assignment','link','other')),
  resource_url text not null,
  is_published boolean not null default false,
  published_at timestamptz,
  created_by uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists live_sessions_schedule_idx
  on public.live_sessions (scheduled_at asc, status);
create index if not exists live_class_publications_session_idx
  on public.live_class_publications (live_session_id, is_published, created_at desc);

alter table public.live_class_publications enable row level security;

-- Replace the previous broad authenticated SELECT policy on live sessions with
-- campus entitlement, active mentor assignment, or administrator access.
drop policy if exists "Authenticated users can view live sessions" on public.live_sessions;
drop policy if exists "MHU eligible users can view live sessions" on public.live_sessions;
create policy "MHU eligible users can view live sessions"
  on public.live_sessions for select to authenticated
  using (
    exists (
      select 1 from public.campus_access ca
      where ca.user_id = (select auth.uid())
        and ca.campus_id = live_sessions.campus_id
        and ca.status = 'active'
        and (ca.expires_at is null or ca.expires_at > now())
    )
    or exists (
      select 1 from public.campus_mentors cm
      where cm.mentor_id = (select auth.uid())
        and cm.campus_id = live_sessions.campus_id
        and cm.status = 'active'
    )
    or exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid()) and p.role = 'admin'
    )
  );

drop policy if exists "MHU mentors and admins can create live sessions" on public.live_sessions;
create policy "MHU mentors and admins can create live sessions"
  on public.live_sessions for insert to authenticated
  with check (
    mentor_id = (select auth.uid())
    and (
      exists (
        select 1 from public.campus_mentors cm
        where cm.mentor_id = (select auth.uid())
          and cm.campus_id = live_sessions.campus_id
          and cm.status = 'active'
      )
      or exists (
        select 1 from public.profiles p
        where p.id = (select auth.uid()) and p.role = 'admin'
      )
    )
  );

drop policy if exists "MHU mentors and admins can update live sessions" on public.live_sessions;
create policy "MHU mentors and admins can update live sessions"
  on public.live_sessions for update to authenticated
  using (
    mentor_id = (select auth.uid())
    and (
      exists (
        select 1 from public.campus_mentors cm
        where cm.mentor_id = (select auth.uid())
          and cm.campus_id = live_sessions.campus_id
          and cm.status = 'active'
      )
      or exists (
        select 1 from public.profiles p
        where p.id = (select auth.uid()) and p.role = 'admin'
      )
    )
  )
  with check (
    mentor_id = (select auth.uid())
    and (
      exists (
        select 1 from public.campus_mentors cm
        where cm.mentor_id = (select auth.uid())
          and cm.campus_id = live_sessions.campus_id
          and cm.status = 'active'
      )
      or exists (
        select 1 from public.profiles p
        where p.id = (select auth.uid()) and p.role = 'admin'
      )
    )
  );

-- Publication visibility is limited to entitled students, assigned mentors,
-- or admins. Authors/mentors can see unpublished drafts.
drop policy if exists "MHU class publications visible to eligible users" on public.live_class_publications;
create policy "MHU class publications visible to eligible users"
  on public.live_class_publications for select to authenticated
  using (
    is_published and exists (
      select 1 from public.live_sessions ls
      where ls.id = live_class_publications.live_session_id
        and (
          exists (
            select 1 from public.campus_access ca
            where ca.user_id = (select auth.uid())
              and ca.campus_id = ls.campus_id
              and ca.status = 'active'
              and (ca.expires_at is null or ca.expires_at > now())
          )
          or exists (
            select 1 from public.campus_mentors cm
            where cm.mentor_id = (select auth.uid())
              and cm.campus_id = ls.campus_id
              and cm.status = 'active'
          )
          or exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid()) and p.role = 'admin'
          )
        )
    )
    or created_by = (select auth.uid())
    or exists (
      select 1 from public.live_sessions ls
      join public.campus_mentors cm on cm.campus_id = ls.campus_id
      where ls.id = live_class_publications.live_session_id
        and cm.mentor_id = (select auth.uid()) and cm.status = 'active'
    )
    or exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid()) and p.role = 'admin'
    )
  );

drop policy if exists "MHU mentors and admins can publish class resources" on public.live_class_publications;
create policy "MHU mentors and admins can publish class resources"
  on public.live_class_publications for insert to authenticated
  with check (
    created_by = (select auth.uid())
    and exists (
      select 1 from public.live_sessions ls
      where ls.id = live_class_publications.live_session_id
        and (
          exists (
            select 1 from public.campus_mentors cm
            where cm.mentor_id = (select auth.uid())
              and cm.campus_id = ls.campus_id
              and cm.status = 'active'
          )
          or exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid()) and p.role = 'admin'
          )
        )
    )
  );

drop policy if exists "MHU mentors and admins can update class resources" on public.live_class_publications;
create policy "MHU mentors and admins can update class resources"
  on public.live_class_publications for update to authenticated
  using (
    exists (
      select 1 from public.live_sessions ls
      where ls.id = live_class_publications.live_session_id
        and (
          exists (
            select 1 from public.campus_mentors cm
            where cm.mentor_id = (select auth.uid())
              and cm.campus_id = ls.campus_id
              and cm.status = 'active'
          )
          or exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid()) and p.role = 'admin'
          )
        )
    )
  )
  with check (
    created_by = (select auth.uid())
    and exists (
      select 1 from public.live_sessions ls
      where ls.id = live_class_publications.live_session_id
        and (
          exists (
            select 1 from public.campus_mentors cm
            where cm.mentor_id = (select auth.uid())
              and cm.campus_id = ls.campus_id
              and cm.status = 'active'
          )
          or exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid()) and p.role = 'admin'
          )
        )
    )
  );

drop policy if exists "MHU mentors and admins can delete class resources" on public.live_class_publications;
create policy "MHU mentors and admins can delete class resources"
  on public.live_class_publications for delete to authenticated
  using (
    exists (
      select 1 from public.live_sessions ls
      where ls.id = live_class_publications.live_session_id
        and (
          exists (
            select 1 from public.campus_mentors cm
            where cm.mentor_id = (select auth.uid())
              and cm.campus_id = ls.campus_id
              and cm.status = 'active'
          )
          or exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid()) and p.role = 'admin'
          )
        )
    )
  );

grant select, insert, update, delete on public.live_class_publications to authenticated;
