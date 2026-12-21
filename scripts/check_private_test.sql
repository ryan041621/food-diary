-- QA-108 operator-only aggregate before a private test. Read-only.
-- Prints counts only: no member IDs, emails, paths or timestamps.
-- Run with the Supabase management API or SQL Editor (needs auth and storage schemas).
select 'auth_users' as check, count(*) as total from auth.users
union all select 'auth_users_without_member', count(*) from auth.users u
  where not exists (select from food_diary.members m where m.id = u.id)
union all select 'social_identities', count(*) from auth.identities where provider <> 'email'
union all select 'sessions', count(*) from auth.sessions
union all select 'sessions_idle_7d', count(*) from auth.sessions where coalesce(updated_at, created_at) < now() - interval '7 days'
union all select 'withdrawals_open', count(*) from food_diary.withdrawals
  where auth_removed_at is null or media_removed_at is null
union all select 'storage_buckets', count(*) from storage.buckets
union all select 'storage_objects', count(*) from storage.objects
union all select 'pilot_objects', count(*) from food_diary.pilot_objects
union all select 'pilot_objects_withdrawn_owner', count(*) from food_diary.pilot_objects p
  join food_diary.withdrawals w on w.member_id = p.owner_id
union all select 'pilot_objects_unreferenced', count(*) from food_diary.pilot_objects p
  where not exists (select from food_diary.food_assets a where a.id = p.photo_id)
    and not exists (select from food_diary.menu_boards b where b.id = p.photo_id)
    and not exists (select from food_diary.receipts r where r.id = p.photo_id)
order by 1;
