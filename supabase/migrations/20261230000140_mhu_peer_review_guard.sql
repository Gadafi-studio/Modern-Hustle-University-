-- Protect assigned peer-review rows from student manipulation of XP or review ownership.
begin;

create or replace function public.mhu_guard_peer_review_update()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if auth.uid() = old.reviewer_id and not public.is_admin() then
    if new.activity_submission_id <> old.activity_submission_id
       or new.reviewer_id <> old.reviewer_id
       or new.reviewee_id <> old.reviewee_id
       or new.xp_awarded is distinct from old.xp_awarded
       or new.reviewed_at is distinct from old.reviewed_at then
      raise exception 'Reviewers cannot change assignment identity, moderation fields, or XP';
    end if;

    if old.status <> 'assigned' or new.status <> 'submitted' then
      raise exception 'Only an assigned review can be submitted by its reviewer';
    end if;

    if length(trim(coalesce(new.feedback, ''))) < 50 then
      raise exception 'Peer review feedback must contain at least 50 characters of actionable detail';
    end if;

    if jsonb_typeof(new.rubric_scores) <> 'object'
       or not (new.rubric_scores ? 'clarity')
       or not (new.rubric_scores ? 'evidence')
       or not (new.rubric_scores ? 'practicality') then
      raise exception 'Peer review must include clarity, evidence, and practicality rubric scores';
    end if;

    if new.submitted_at is null then
      new.submitted_at = now();
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists peer_reviews_guard_update on public.peer_reviews;
create trigger peer_reviews_guard_update
before update on public.peer_reviews
for each row execute function public.mhu_guard_peer_review_update();

commit;
