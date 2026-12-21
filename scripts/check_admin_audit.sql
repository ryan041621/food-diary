-- QA-105 operator-only aggregate. Read-only: no member IDs, report IDs, reasons or timestamps.
-- Requires the moderation and sanctions SQL. Every report action bumps reports.version by one
-- and records admin_audit(report_id, version) in the same transaction, so a report at version N
-- must have exactly one audit row for each version 2..N.
with audit as (
  select a.report_id, a.version, r.version as current_version
  from food_diary.admin_audit a
  left join food_diary.reports r on r.id = a.report_id
), gaps as (
  select r.id, count(*) as missing
  from food_diary.reports r
  cross join lateral generate_series(2, r.version) v(version)
  where not exists (select from food_diary.admin_audit a where a.report_id = r.id and a.version = v.version)
  group by r.id
)
select 'withdrawn_staff' as check, count(*) as total
  from food_diary.staff s join food_diary.withdrawals w on w.member_id = s.member_id
union all
select 'reports_missing_audit', count(*) from gaps
union all
select 'missing_audit_versions', coalesce(sum(missing), 0) from gaps
union all
select 'audit_beyond_report', count(*) from audit
  where current_version is null or version < 2 or version > current_version
union all
select 'withdrawn_actor_audit', count(*) from food_diary.admin_audit a
  join food_diary.withdrawals w on w.member_id = a.actor
union all
select 'staff', count(*) from food_diary.staff
union all
select 'audited_reports', count(distinct report_id) from food_diary.admin_audit;
