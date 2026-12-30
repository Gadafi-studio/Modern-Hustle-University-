-- Allow enrolled campus learners to discover active cohorts so hybrid self-enrollment can work.
begin;
drop policy if exists cohorts_read_member_or_staff on public.cohorts;
create policy cohorts_read_member_or_staff on public.cohorts
for select to authenticated
using (
  public.is_admin()
  or public.mhu_is_campus_mentor(campus_id)
  or public.mhu_is_cohort_member(id, 'student')
  or (
    status = 'active'
    and exists (
      select 1 from public.campus_access ca
      where ca.campus_id = cohorts.campus_id
        and ca.user_id = auth.uid()
        and ca.status = 'active'
        and (ca.expires_at is null or ca.expires_at > now())
    )
  )
);
commit;
