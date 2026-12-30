-- MHU Weekly Learning System — use a SECURITY DEFINER entitlement helper for RLS checks
begin;

create or replace function public.mhu_has_active_campus_access(p_campus_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.campus_access ca
    where ca.campus_id = p_campus_id
      and ca.user_id = auth.uid()
      and ca.status = 'active'
      and (ca.expires_at is null or ca.expires_at > now())
  );
$$;

drop policy if exists cohorts_read_member_or_staff on public.cohorts;
create policy cohorts_read_member_or_staff on public.cohorts
for select to authenticated
using (
  public.is_admin()
  or public.mhu_is_campus_mentor(campus_id)
  or public.mhu_is_cohort_member(id, 'student')
  or (status = 'active' and public.mhu_has_active_campus_access(campus_id))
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
      where c.id = cohort_id
        and c.status = 'active'
        and public.mhu_has_active_campus_access(c.campus_id)
    )
  )
);

drop policy if exists weekly_activities_read_eligible on public.weekly_activities;
create policy weekly_activities_read_eligible on public.weekly_activities
for select to authenticated
using (
  public.is_admin()
  or public.mhu_is_campus_mentor(campus_id)
  or (
    status = 'published'
    and (publish_at is null or publish_at <= now())
    and public.mhu_has_active_campus_access(campus_id)
    and (cohort_id is null or public.mhu_is_cohort_member(cohort_id, 'student'))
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
      and public.mhu_has_active_campus_access(a.campus_id)
      and (a.cohort_id is null or public.mhu_is_cohort_member(a.cohort_id, 'student'))
  )
);

drop policy if exists activity_submissions_update_owner_or_staff on public.activity_submissions;
create policy activity_submissions_update_owner_or_staff on public.activity_submissions
for update to authenticated
using (
  (
    user_id = auth.uid()
    and status not in ('approved','rejected')
    and exists (
      select 1 from public.weekly_activities a
      where a.id = activity_id
        and public.mhu_has_active_campus_access(a.campus_id)
        and (a.cohort_id is null or public.mhu_is_cohort_member(a.cohort_id, 'student'))
    )
  )
  or public.is_admin()
  or exists (
    select 1 from public.weekly_activities a
    where a.id = activity_id and public.mhu_is_campus_mentor(a.campus_id)
  )
)
with check (
  (
    user_id = auth.uid()
    and exists (
      select 1 from public.weekly_activities a
      where a.id = activity_id
        and public.mhu_has_active_campus_access(a.campus_id)
        and (a.cohort_id is null or public.mhu_is_cohort_member(a.cohort_id, 'student'))
    )
  )
  or public.is_admin()
  or exists (
    select 1 from public.weekly_activities a
    where a.id = activity_id and public.mhu_is_campus_mentor(a.campus_id)
  )
);

commit;
