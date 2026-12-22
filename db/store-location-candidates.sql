begin;
-- DEV-095 · 바로 등록한 식당의 위치 후보.
-- 회원이 지도에서 확인한 식당 위치(공공데이터 좌표에서 시작했는지 함께 기록)를 후보로만 보관한다.
-- 위치 인증·주변 검색·랭킹은 운영자가 확정한 food_diary.store_locations만 쓴다(verification.sql 원칙 유지).
-- 회원의 현재 위치는 저장하지 않는다.
create table if not exists food_diary.store_location_candidates (
  store_id uuid not null references food_diary.stores,
  author uuid not null references food_diary.members,
  latitude double precision not null check(latitude between 33 and 39),
  longitude double precision not null check(longitude between 124 and 132),
  from_public boolean not null default false,
  created_at timestamptz not null default now(),
  primary key(store_id,author)
);
revoke all on food_diary.store_location_candidates from public,anon,authenticated;

create or replace function public.food_diary_register_store_at(name_input text,address_input text,
  lat_input double precision,lng_input double precision,public_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  saved jsonb;
begin
  if to_regclass('food_diary.photo_signing') is not null then
    if exists(select from food_diary.photo_signing) then raise sqlstate 'PT403'; end if;
  end if;
  if lat_input is null or lng_input is null or lat_input not between 33 and 39
    or lng_input not between 124 and 132 or public_input is null then
    raise sqlstate 'PT400' using message='Invalid location';
  end if;
  saved:=food_diary.register_observed_store(name_input,address_input);
  insert into food_diary.store_location_candidates(store_id,author,latitude,longitude,from_public)
    values((saved->>'id')::uuid,food_diary.active_uid(),lat_input,lng_input,public_input)
    on conflict(store_id,author) do update set latitude=excluded.latitude,longitude=excluded.longitude,
      from_public=excluded.from_public,created_at=now();
  return saved||jsonb_build_object('locationCandidate',true);
end $$;
revoke all on function public.food_diary_register_store_at(text,text,double precision,double precision,boolean) from public,anon;
grant execute on function public.food_diary_register_store_at(text,text,double precision,double precision,boolean) to authenticated;

-- 위치 검토 화면에 최근 후보 하나와 후보 수를 함께 보여 준다. 작성자는 공개하지 않는다.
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
          'count',(select count(*) from food_diary.store_location_candidates x where x.store_id=s.id))
        from food_diary.store_location_candidates c where c.store_id=s.id
        order by c.created_at desc limit 1))
    from food_diary.stores s left join food_diary.store_locations l on l.store_id=s.id
    left join food_diary.regions n on n.id=s.region_id and n.depth=3
    left join food_diary.regions d on d.id=n.parent_id left join food_diary.regions p on p.id=d.parent_id
    left join lateral (select * from food_diary.location_history where store_id=s.id order by version desc limit 1) h on true
    where s.id=store_input and s.state='active');
end $$;
notify pgrst, 'reload schema';
commit;
