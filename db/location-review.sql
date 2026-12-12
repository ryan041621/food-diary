begin;
-- Only independently verified store coordinates are stored here.
create table if not exists food_diary.location_history (
  store_id uuid not null references food_diary.stores,
  version integer not null check(version>0),
  region_id uuid not null references food_diary.regions,
  latitude double precision not null check(latitude between -90 and 90),
  longitude double precision not null check(longitude between -180 and 180),
  reviewer uuid not null references food_diary.members,
  reason text not null check(length(trim(reason)) between 1 and 500),
  reviewed_at timestamptz not null default now(),
  primary key(store_id,version)
);
revoke all on food_diary.location_history from public,anon,authenticated;

create or replace function public.food_diary_location(store_input uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role in ('moderator','auditor'))
    then raise sqlstate 'PT403'; end if;
  return (select jsonb_build_object('latitude',l.latitude,'longitude',l.longitude,
      'province',p.name,'district',d.name,'town',n.name,'version',coalesce(h.version,0),
      'reviewedAt',h.reviewed_at,'reason',h.reason)
    from food_diary.stores s left join food_diary.store_locations l on l.store_id=s.id
    left join food_diary.regions n on n.id=s.region_id and n.depth=3
    left join food_diary.regions d on d.id=n.parent_id left join food_diary.regions p on p.id=d.parent_id
    left join lateral (select * from food_diary.location_history where store_id=s.id order by version desc limit 1) h on true
    where s.id=store_input and s.state='active');
end $$;

create or replace function public.food_diary_set_location(store_input uuid,version_input integer,
  lat_input double precision,lon_input double precision,province_input text,district_input text,town_input text,reason_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  prior jsonb;
  names text[]:=array[trim(province_input),trim(district_input),trim(town_input)];
  parent uuid;
  child uuid;
begin
  perform 1 from food_diary.staff where member_id=actor and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if lat_input is null or lon_input is null or lat_input not between -90 and 90 or lon_input not between -180 and 180
    or version_input is null or version_input<0 or coalesce(length(trim(reason_input)),0) not between 1 and 500
    or exists(select from unnest(names) x where coalesce(length(x),0) not between 1 and 80 or x ~ '[[:cntrl:]]')
    then raise sqlstate 'PT400'; end if;
  perform 1 from food_diary.stores where id=store_input and state='active' for update;
  if not found then raise sqlstate 'PT404'; end if;
  prior:=public.food_diary_location(store_input);
  if (prior->>'version')::int<>version_input then
    if (prior->>'version')::int=version_input+1 and exists(select from food_diary.location_history h
      where h.store_id=store_input and h.version=version_input+1 and h.reviewer=actor
      and h.latitude=lat_input and h.longitude=lon_input and h.reason=trim(reason_input))
      and array[prior->>'province',prior->>'district',prior->>'town']=names then return prior; end if;
    raise sqlstate 'PT409';
  end if;
  for i in 1..3 loop
    insert into food_diary.regions(name,depth,parent_id) values(names[i],i,parent)
      on conflict(parent_id,name) do nothing;
    select id into strict child from food_diary.regions where parent_id is not distinct from parent and name=names[i];
    parent:=child;
  end loop;
  insert into food_diary.store_locations(store_id,latitude,longitude) values(store_input,lat_input,lon_input)
    on conflict(store_id) do update set latitude=excluded.latitude,longitude=excluded.longitude;
  update food_diary.stores set region_id=child where id=store_input;
  insert into food_diary.location_history(store_id,version,region_id,latitude,longitude,reviewer,reason)
    values(store_input,version_input+1,child,lat_input,lon_input,actor,trim(reason_input));
  return public.food_diary_location(store_input);
end $$;

-- Present only the validation results and approximate interval, not a private
-- review, member identity, receipt, capture token, actual time or coordinates.
create or replace function public.food_diary_revisit_queue()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role='moderator')
    then raise sqlstate 'PT403'; end if;
  return jsonb_build_object('items',coalesce((select jsonb_agg(jsonb_build_object(
    'visitId',q.id,'storeName',q.name,'address',q.address,'minutesApart',q.minutes,
    'eligible',q.eligible) order by q.issued_at,q.id) from (
      select v.id,s.name,s.address,c.issued_at,
        (select floor(min(abs(extract(epoch from other.issued_at-c.issued_at)))/60)::int
          from food_diary.captures other join food_diary.visits ov on ov.id=other.visit_id
          where other.member_id=v.member_id and other.outcome='verified' and ov.id<>v.id
            and food_diary.store_identity(ov.store_id)=food_diary.store_identity(v.store_id)) minutes,
        (r.deleted_at is null and r.hidden_at is null and not exists(select from food_diary.sanctions x
          where x.visit_id=v.id and x.kind='revoke_xp' and x.overturned_at is null)) eligible
      from food_diary.visits v join food_diary.captures c on c.visit_id=v.id and c.outcome='pending'
      join food_diary.reviews r on r.food_asset_id=c.photo_id join food_diary.stores s on s.id=v.store_id
      where v.verification='pending' and v.member_id<>food_diary.active_uid()
      order by c.issued_at,v.id limit 20
    ) q),'[]'::jsonb));
end $$;
revoke all on function public.food_diary_revisit_queue(),public.food_diary_location(uuid),
 public.food_diary_set_location(uuid,integer,double precision,double precision,text,text,text,text) from public,anon;
grant execute on function public.food_diary_revisit_queue(),public.food_diary_location(uuid),
 public.food_diary_set_location(uuid,integer,double precision,double precision,text,text,text,text) to authenticated;
commit;
