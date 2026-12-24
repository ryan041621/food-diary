begin;
-- DEV-102 · 공공데이터 위치가 다르다는 회원 알림.
-- 회원은 ‘위치가 달라요’만 누르고, 운영자가 식당 위치 검토에서 확정한다. 등록·방문 기록은 막지 않는다.
alter table food_diary.store_location_candidates
  add column if not exists wrong_reported boolean not null default false;

drop function if exists public.food_diary_register_store_at(text,text,double precision,double precision,boolean);
create or replace function public.food_diary_register_store_at(name_input text,address_input text,
  lat_input double precision,lng_input double precision,public_input boolean,wrong_input boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  saved jsonb;
begin
  if to_regclass('food_diary.photo_signing') is not null then
    if exists(select from food_diary.photo_signing) then raise sqlstate 'PT403'; end if;
  end if;
  if lat_input is null or lng_input is null or lat_input not between 33 and 39
    or lng_input not between 124 and 132 or public_input is null or wrong_input is null
    or (wrong_input and not public_input) then
    raise sqlstate 'PT400' using message='Invalid location';
  end if;
  saved:=food_diary.register_observed_store(name_input,address_input);
  insert into food_diary.store_location_candidates(store_id,author,latitude,longitude,from_public,wrong_reported)
    values((saved->>'id')::uuid,food_diary.active_uid(),lat_input,lng_input,public_input,wrong_input)
    on conflict(store_id,author) do update set latitude=excluded.latitude,longitude=excluded.longitude,
      from_public=excluded.from_public,wrong_reported=excluded.wrong_reported,created_at=now();
  return saved||jsonb_build_object('locationCandidate',true);
end $$;
revoke all on function public.food_diary_register_store_at(text,text,double precision,double precision,boolean,boolean) from public,anon;
grant execute on function public.food_diary_register_store_at(text,text,double precision,double precision,boolean,boolean) to authenticated;

-- 마지막 위치 검토 뒤에 들어온 알림만 대기로 센다.
create or replace function food_diary.location_report_pending(store_input uuid)
returns bigint language sql stable set search_path='' as $$
  select count(*) from food_diary.store_location_candidates c
  where c.store_id=store_input and c.wrong_reported
    and c.created_at > coalesce((select max(h.reviewed_at) from food_diary.location_history h where h.store_id=store_input),'-infinity')
$$;
revoke all on function food_diary.location_report_pending(uuid) from public,anon,authenticated;

create or replace function public.food_diary_location_reports()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role='moderator')
    then raise sqlstate 'PT403'; end if;
  return jsonb_build_object('items',coalesce((select jsonb_agg(jsonb_build_object(
      'id',s.id,'name',s.name,'address',s.address,'reports',x.n) order by x.n desc,s.name,s.id)
    from food_diary.stores s
    cross join lateral (select food_diary.location_report_pending(s.id) n) x
    where s.state='active' and x.n>0),'[]'::jsonb));
end $$;
revoke all on function public.food_diary_location_reports() from public,anon;
grant execute on function public.food_diary_location_reports() to authenticated;

create or replace function public.food_diary_location(store_input uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role in ('moderator','auditor'))
    then raise sqlstate 'PT403'; end if;
  return (select jsonb_build_object('latitude',l.latitude,'longitude',l.longitude,
      'province',p.name,'district',d.name,'town',n.name,'version',coalesce(h.version,0),
      'reviewedAt',h.reviewed_at,'reason',h.reason,
      'candidate',(select jsonb_build_object('latitude',c.latitude,'longitude',c.longitude,
          'fromPublic',c.from_public,'createdAt',c.created_at,
          'count',(select count(*) from food_diary.store_location_candidates x where x.store_id=s.id),
          'wrongReports',food_diary.location_report_pending(s.id))
        from food_diary.store_location_candidates c where c.store_id=s.id
        order by c.created_at desc limit 1))
    from food_diary.stores s left join food_diary.store_locations l on l.store_id=s.id
    left join food_diary.regions n on n.id=s.region_id and n.depth=3
    left join food_diary.regions d on d.id=n.parent_id left join food_diary.regions p on p.id=d.parent_id
    left join lateral (select * from food_diary.location_history where store_id=s.id order by version desc limit 1) h on true
    where s.id=store_input and s.state='active');
end $$;

create or replace function public.food_diary_admin_pending()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  staff_role text;
begin
  select role into staff_role from food_diary.staff where member_id=actor;
  if staff_role is null or staff_role not in ('moderator','auditor') then raise sqlstate 'PT403'; end if;
  return jsonb_build_object(
    'reports',(select count(*) from food_diary.reports where status='pending'),
    'appeals',(select count(*) from food_diary.appeals where decision is null))
    || case when staff_role='moderator' then jsonb_build_object(
      'menus',(select count(*) from food_diary.menu_candidates c where c.contributor_id<>actor
        and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id)),
      'revisits',(select count(*) from food_diary.visits v
        join food_diary.captures c on c.visit_id=v.id and c.outcome='pending'
        join food_diary.reviews r on r.food_asset_id=c.photo_id
        where v.verification='pending' and v.member_id<>actor),
      'stores',(select count(*) from food_diary.store_submissions
        where decided_at is null and author<>actor),
      'locations',(select count(*) from food_diary.stores s
        where s.state='active' and food_diary.location_report_pending(s.id)>0)) else '{}'::jsonb end;
end $$;
revoke all on function public.food_diary_admin_pending() from public,anon;
grant execute on function public.food_diary_admin_pending() to authenticated;

notify pgrst, 'reload schema';
commit;
