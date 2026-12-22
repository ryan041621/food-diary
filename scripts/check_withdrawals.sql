-- Operator-only aggregate for installations with photo-pilot.sql.
-- This reads recorded evidence. It cannot inspect Auth, social providers or R2.
with checks as (
  select auth_removed_at is null as auth_pending,
         media_removed_at is null as media_pending,
         auth_removed_at not between requested_at and statement_timestamp()
           or media_removed_at not between requested_at and statement_timestamp()
           or exists (select from food_diary.pilot_objects p where p.owner_id = w.member_id)
           as needs_review
  from food_diary.withdrawals w
)
select case
         when needs_review then 'recheck'
         when auth_pending and media_pending then 'both_pending'
         when auth_pending then 'auth_pending'
         when media_pending then 'media_pending'
         else 'both_recorded'
       end as stage, count(*) as accounts
from checks
group by stage
order by stage;
