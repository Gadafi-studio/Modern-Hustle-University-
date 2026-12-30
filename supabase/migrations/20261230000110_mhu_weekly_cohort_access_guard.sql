-- MHU Weekly Learning System — enforce active campus entitlement for cohort activities
begin;

drop policy if exists weekly_activities_read_eligible on public.weekly_activities;
create policy weekly_activities_read_eligible on public.weekly_activities
for select to authenticated
using (
  public.is_admin()
  or public.mhu_is_campus_mentor(campus_id)
  or (
    status = 'published'
    and (publish_at is null or publish_at <= now())
    and exists (
      select 1 from public.campus_access ca
      where ca.campus_id = weekly_activities.campus_id
        and ca.user_id = auth.uid()
        and ca.status = 'active'
        and (ca.expires_at is null or ca.expires_at > now())
    )
    and (
      cohort_id is null
      or public.mhu_is_cohort_member(cohort_id, 'student')
    )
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
    join public.campus_access ca on ca.campus_id = a.campus_id
    where a.id = activity_id
      and a.status = 'published'
      and (a.publish_at is null or a.publish_at <= now())
      and (a.due_at is null or a.due_at >= now())
      and ca.user_id = auth.uid()
      and ca.status = 'active'
      and (ca.expires_at is null or ca.expires_at > now())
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
      join public.campus_access ca on ca.campus_id = a.campus_id
      where a.id = activity_id
        and ca.user_id = auth.uid()
        and ca.status = 'active'
        and (ca.expires_at is null or ca.expires_at > now())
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
      join public.campus_access ca on ca.campus_id = a.campus_id
      where a.id = activity_id
        and ca.user_id = auth.uid()
        and ca.status = 'active'
        and (ca.expires_at is null or ca.expires_at > now())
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
