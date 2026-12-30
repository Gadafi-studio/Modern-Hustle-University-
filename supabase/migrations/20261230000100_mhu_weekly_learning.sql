-- MHU Weekly Learning System — foundation migration
-- Hybrid cohorts + campus-wide activities; Wednesday lesson drops support sequence/manual selection.
-- Apply to the Modern Hustle University Supabase project.

begin;

create table if not exists public.cohorts (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses(id) on delete cascade,
  name text not null,
  description text,
  start_date date,
  end_date date,
  timezone text not null default 'Africa/Nairobi',
  status text not null default 'draft'
    check (status in ('draft','active','completed','archived')),
  created_by uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint cohorts_dates_check check (end_date is null or start_date is null or end_date >= start_date),
  constraint cohorts_name_nonblank check (length(trim(name)) > 0)
);

create unique index if not exists cohorts_campus_name_unique
  on public.cohorts (campus_id, lower(name));

create table if not exists public.cohort_memberships (
  id uuid primary key default gen_random_uuid(),
  cohort_id uuid not null references public.cohorts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'student' check (role in ('student','mentor')),
  status text not null default 'active' check (status in ('invited','active','removed')),
  joined_at timestamptz not null default now(),
  unique (cohort_id, user_id)
);

create index if not exists cohort_memberships_user_status_idx
  on public.cohort_memberships (user_id, status);
create index if not exists cohort_memberships_cohort_status_idx
  on public.cohort_memberships (cohort_id, status);

create table if not exists public.weekly_activities (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses(id) on delete cascade,
  cohort_id uuid references public.cohorts(id) on delete cascade,
  lesson_id uuid references public.lessons(id) on delete set null,
  activity_type text not null check (activity_type in ('field_report','lesson_drop','wins_board','peer_review')),
  lesson_assignment_mode text not null default 'manual'
    check (lesson_assignment_mode in ('sequence','manual')),
  title text not null,
  description text,
  instructions jsonb not null default '{}'::jsonb,
  resource_urls jsonb not null default '[]'::jsonb,
  publish_at timestamptz,
  due_at timestamptz,
  status text not null default 'draft' check (status in ('draft','scheduled','published','closed','archived')),
  xp_reward integer not null default 0 check (xp_reward >= 0 and xp_reward <= 1000),
  created_by uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint weekly_activities_dates_check check (due_at is null or publish_at is null or due_at >= publish_at),
  constraint weekly_activities_title_nonblank check (length(trim(title)) > 0)
);

create index if not exists weekly_activities_campus_status_publish_idx
  on public.weekly_activities (campus_id, status, publish_at);
create index if not exists weekly_activities_cohort_status_publish_idx
  on public.weekly_activities (cohort_id, status, publish_at);
create index if not exists weekly_activities_lesson_idx
  on public.weekly_activities (lesson_id);

create table if not exists public.activity_submissions (
  id uuid primary key default gen_random_uuid(),
  activity_id uuid not null references public.weekly_activities(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  content jsonb not null default '{}'::jsonb,
  proof_url text,
  status text not null default 'draft'
    check (status in ('draft','submitted','under_review','approved','revision_requested','rejected')),
  mentor_feedback text,
  reviewed_by uuid references public.profiles(id) on delete set null,
  reviewed_at timestamptz,
  submitted_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (activity_id, user_id)
);

create index if not exists activity_submissions_user_status_idx
  on public.activity_submissions (user_id, status);
create index if not exists activity_submissions_activity_status_idx
  on public.activity_submissions (activity_id, status);

create table if not exists public.peer_reviews (
  id uuid primary key default gen_random_uuid(),
  activity_submission_id uuid not null references public.activity_submissions(id) on delete cascade,
  reviewer_id uuid not null references public.profiles(id) on delete cascade,
  reviewee_id uuid not null references public.profiles(id) on delete cascade,
  feedback text,
  rubric_scores jsonb not null default '{}'::jsonb,
  status text not null default 'assigned' check (status in ('assigned','submitted','approved','rejected')),
  xp_awarded integer not null default 0 check (xp_awarded >= 0 and xp_awarded <= 1000),
  submitted_at timestamptz,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  constraint peer_reviews_no_self_review check (reviewer_id <> reviewee_id),
  unique (activity_submission_id, reviewer_id)
);

create index if not exists peer_reviews_reviewer_status_idx
  on public.peer_reviews (reviewer_id, status);
create index if not exists peer_reviews_reviewee_status_idx
  on public.peer_reviews (reviewee_id, status);

-- Idempotent reward ledger; writes will be allowed only through a secured RPC in a later implementation step.
create table if not exists public.mhu_xp_awards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  source_key text not null,
  source_entity_id uuid not null,
  amount integer not null check (amount > 0 and amount <= 1000),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (user_id, source_key, source_entity_id)
);

create index if not exists mhu_xp_awards_user_created_idx
  on public.mhu_xp_awards (user_id, created_at desc);

-- Security-definer helpers prevent recursive membership-policy evaluation.
create or replace function public.mhu_is_campus_mentor(p_campus_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.campus_mentors cm
    where cm.campus_id = p_campus_id
      and cm.mentor_id = auth.uid()
      and cm.status = 'active'
  );
$$;

create or replace function public.mhu_is_cohort_member(p_cohort_id uuid, p_role text default 'student')
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.cohort_memberships m
    where m.cohort_id = p_cohort_id
      and m.user_id = auth.uid()
      and m.role = p_role
      and m.status = 'active'
  );
$$;

create or replace function public.mhu_touch_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists weekly_activities_touch_updated_at on public.weekly_activities;
create trigger weekly_activities_touch_updated_at
before update on public.weekly_activities
for each row execute function public.mhu_touch_updated_at();

drop trigger if exists activity_submissions_touch_updated_at on public.activity_submissions;
create trigger activity_submissions_touch_updated_at
before update on public.activity_submissions
for each row execute function public.mhu_touch_updated_at();

-- Protect review fields and identity from student-side updates.
create or replace function public.mhu_guard_activity_submission_update()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if auth.uid() = old.user_id and not public.is_admin() then
    if new.user_id <> old.user_id
       or new.activity_id <> old.activity_id
       or new.mentor_feedback is distinct from old.mentor_feedback
       or new.reviewed_by is distinct from old.reviewed_by
       or new.reviewed_at is distinct from old.reviewed_at then
      raise exception 'Students cannot change submission identity or mentor review fields';
    end if;

    if new.status not in ('draft','submitted') then
      raise exception 'Students may only save drafts or submit work';
    end if;

    if old.status in ('approved','rejected') then
      raise exception 'This submission is locked';
    end if;

    if new.status = 'submitted' and new.submitted_at is null then
      new.submitted_at = now();
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists activity_submissions_guard_update on public.activity_submissions;
create trigger activity_submissions_guard_update
before update on public.activity_submissions
for each row execute function public.mhu_guard_activity_submission_update();

alter table public.cohorts enable row level security;
alter table public.cohort_memberships enable row level security;
alter table public.weekly_activities enable row level security;
alter table public.activity_submissions enable row level security;
alter table public.peer_reviews enable row level security;
alter table public.mhu_xp_awards enable row level security;

-- Cohorts: students see their active cohorts; assigned campus mentors and admins manage/read.
drop policy if exists cohorts_read_member_or_staff on public.cohorts;
create policy cohorts_read_member_or_staff on public.cohorts
for select to authenticated
using (
  public.is_admin()
  or public.mhu_is_campus_mentor(campus_id)
  or public.mhu_is_cohort_member(id, 'student')
);

drop policy if exists cohorts_insert_staff on public.cohorts;
create policy cohorts_insert_staff on public.cohorts
for insert to authenticated
with check (public.is_admin() or public.mhu_is_campus_mentor(campus_id));

drop policy if exists cohorts_update_staff on public.cohorts;
create policy cohorts_update_staff on public.cohorts
for update to authenticated
using (public.is_admin() or public.mhu_is_campus_mentor(campus_id))
with check (public.is_admin() or public.mhu_is_campus_mentor(campus_id));

drop policy if exists cohorts_delete_admin on public.cohorts;
create policy cohorts_delete_admin on public.cohorts
for delete to authenticated
using (public.is_admin());

-- Memberships: self-read plus staff access scoped to campus.
drop policy if exists cohort_memberships_read_self_or_staff on public.cohort_memberships;
create policy cohort_memberships_read_self_or_staff on public.cohort_memberships
for select to authenticated
using (
  user_id = auth.uid()
  or public.is_admin()
  or exists (
    select 1 from public.cohorts c
    where c.id = cohort_id and public.mhu_is_campus_mentor(c.campus_id)
  )
);

drop policy if exists cohort_memberships_insert_staff_or_eligible_self on public.cohort_memberships;
create policy cohort_memberships_insert_staff_or_eligible_self on public.cohort_memberships
for insert to authenticated
with check (
  public.is_admin()
  or exists (
    select 1 from public.cohorts c
    where c.id = cohort_id
      and public.mhu_is_campus_mentor(c.campus_id)
  )
  or (
    user_id = auth.uid()
    and role = 'student'
    and status = 'active'
    and exists (
      select 1 from public.cohorts c
      join public.campus_access ca on ca.campus_id = c.campus_id
      where c.id = cohort_id
        and c.status = 'active'
        and ca.user_id = auth.uid()
        and ca.status = 'active'
        and (ca.expires_at is null or ca.expires_at > now())
    )
  )
);

drop policy if exists cohort_memberships_update_staff on public.cohort_memberships;
create policy cohort_memberships_update_staff on public.cohort_memberships
for update to authenticated
using (
  public.is_admin()
  or exists (
    select 1 from public.cohorts c
    where c.id = cohort_id and public.mhu_is_campus_mentor(c.campus_id)
  )
)
with check (
  public.is_admin()
  or exists (
    select 1 from public.cohorts c
    where c.id = cohort_id and public.mhu_is_campus_mentor(c.campus_id)
  )
);

drop policy if exists cohort_memberships_delete_staff on public.cohort_memberships;
create policy cohort_memberships_delete_staff on public.cohort_memberships
for delete to authenticated
using (
  public.is_admin()
  or exists (
    select 1 from public.cohorts c
    where c.id = cohort_id and public.mhu_is_campus_mentor(c.campus_id)
  )
);

-- Activities: eligible learners see published activities; mentors/admins manage campus activities.
drop policy if exists weekly_activities_read_eligible on public.weekly_activities;
create policy weekly_activities_read_eligible on public.weekly_activities
for select to authenticated
using (
  public.is_admin()
  or public.mhu_is_campus_mentor(campus_id)
  or (
    status = 'published'
    and (publish_at is null or publish_at <= now())
    and (
      (cohort_id is null and exists (
        select 1 from public.campus_access ca
        where ca.campus_id = weekly_activities.campus_id
          and ca.user_id = auth.uid()
          and ca.status = 'active'
          and (ca.expires_at is null or ca.expires_at > now())
      ))
      or public.mhu_is_cohort_member(cohort_id, 'student')
    )
  )
);

drop policy if exists weekly_activities_insert_staff on public.weekly_activities;
create policy weekly_activities_insert_staff on public.weekly_activities
for insert to authenticated
with check (
  public.is_admin()
  or (
    public.mhu_is_campus_mentor(campus_id)
    and (cohort_id is null or exists (
      select 1 from public.cohorts c where c.id = cohort_id and c.campus_id = weekly_activities.campus_id
    ))
  )
);

drop policy if exists weekly_activities_update_staff on public.weekly_activities;
create policy weekly_activities_update_staff on public.weekly_activities
for update to authenticated
using (public.is_admin() or public.mhu_is_campus_mentor(campus_id))
with check (
  public.is_admin()
  or (
    public.mhu_is_campus_mentor(campus_id)
    and (cohort_id is null or exists (
      select 1 from public.cohorts c where c.id = cohort_id and c.campus_id = weekly_activities.campus_id
    ))
  )
);

drop policy if exists weekly_activities_delete_admin on public.weekly_activities;
create policy weekly_activities_delete_admin on public.weekly_activities
for delete to authenticated
using (public.is_admin());

-- Submissions: learners own their work; assigned campus mentors/admins review it.
drop policy if exists activity_submissions_read_owner_or_staff on public.activity_submissions;
create policy activity_submissions_read_owner_or_staff on public.activity_submissions
for select to authenticated
using (
  user_id = auth.uid()
  or public.is_admin()
  or exists (
    select 1 from public.weekly_activities a
    where a.id = activity_id and public.mhu_is_campus_mentor(a.campus_id)
  )
);

drop policy if exists activity_submissions_insert_owner_eligible on public.activity_submissions;
create policy activity_submissions_insert_owner_eligible on public.activity_submissions
for insert to authenticated
with check (
  user_id = auth.uid()
  and status in ('draft','submitted')
  and exists (
    select 1 from public.weekly_activities a
    where a.id = activity_id
      and a.status = 'published'
      and (a.publish_at is null or a.publish_at <= now())
      and (a.due_at is null or a.due_at >= now())
      and (
        (a.cohort_id is null and exists (
          select 1 from public.campus_access ca
          where ca.campus_id = a.campus_id
            and ca.user_id = auth.uid()
            and ca.status = 'active'
            and (ca.expires_at is null or ca.expires_at > now())
        ))
        or public.mhu_is_cohort_member(a.cohort_id, 'student')
      )
  )
);

drop policy if exists activity_submissions_update_owner_or_staff on public.activity_submissions;
create policy activity_submissions_update_owner_or_staff on public.activity_submissions
for update to authenticated
using (
  (user_id = auth.uid() and status not in ('approved','rejected'))
  or public.is_admin()
  or exists (
    select 1 from public.weekly_activities a
    where a.id = activity_id and public.mhu_is_campus_mentor(a.campus_id)
  )
)
with check (
  user_id = auth.uid()
  or public.is_admin()
  or exists (
    select 1 from public.weekly_activities a
    where a.id = activity_id and public.mhu_is_campus_mentor(a.campus_id)
  )
);

drop policy if exists activity_submissions_delete_admin on public.activity_submissions;
create policy activity_submissions_delete_admin on public.activity_submissions
for delete to authenticated
using (public.is_admin());

-- Peer reviews: assigned reviewer/reviewee can see their review; authorized mentors moderate.
drop policy if exists peer_reviews_read_participant_or_staff on public.peer_reviews;
create policy peer_reviews_read_participant_or_staff on public.peer_reviews
for select to authenticated
using (
  reviewer_id = auth.uid()
  or reviewee_id = auth.uid()
  or public.is_admin()
  or exists (
    select 1
    from public.activity_submissions s
    join public.weekly_activities a on a.id = s.activity_id
    where s.id = activity_submission_id
      and public.mhu_is_campus_mentor(a.campus_id)
  )
);

drop policy if exists peer_reviews_insert_staff on public.peer_reviews;
create policy peer_reviews_insert_staff on public.peer_reviews
for insert to authenticated
with check (
  public.is_admin()
  or exists (
    select 1
    from public.activity_submissions s
    join public.weekly_activities a on a.id = s.activity_id
    where s.id = activity_submission_id
      and public.mhu_is_campus_mentor(a.campus_id)
  )
);

drop policy if exists peer_reviews_update_reviewer_or_staff on public.peer_reviews;
create policy peer_reviews_update_reviewer_or_staff on public.peer_reviews
for update to authenticated
using (
  (reviewer_id = auth.uid() and status = 'assigned')
  or public.is_admin()
  or exists (
    select 1
    from public.activity_submissions s
    join public.weekly_activities a on a.id = s.activity_id
    where s.id = activity_submission_id
      and public.mhu_is_campus_mentor(a.campus_id)
  )
)
with check (
  reviewer_id = auth.uid()
  or public.is_admin()
  or exists (
    select 1
    from public.activity_submissions s
    join public.weekly_activities a on a.id = s.activity_id
    where s.id = activity_submission_id
      and public.mhu_is_campus_mentor(a.campus_id)
  )
);

drop policy if exists peer_reviews_delete_admin on public.peer_reviews;
create policy peer_reviews_delete_admin on public.peer_reviews
for delete to authenticated
using (public.is_admin());

-- XP awards are read-only to users; only a later vetted SECURITY DEFINER award RPC may insert.
drop policy if exists mhu_xp_awards_read_own_or_admin on public.mhu_xp_awards;
create policy mhu_xp_awards_read_own_or_admin on public.mhu_xp_awards
for select to authenticated
using (user_id = auth.uid() or public.is_admin());

commit;
