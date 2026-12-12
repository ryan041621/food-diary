begin;
-- A store points to a neighborhood. Only an operator may maintain this hierarchy.
create table if not exists food_diary.regions (
  id uuid primary key default gen_random_uuid(),
  name text not null check(length(trim(name)) between 1 and 80),
  depth integer not null check(depth between 1 and 3),
  parent_id uuid,
  parent_depth integer generated always as (depth-1) stored,
  unique(id,depth),
  foreign key(parent_id,parent_depth) references food_diary.regions(id,depth),
  check((depth=1)=(parent_id is null))
);
create unique index if not exists region_names on food_diary.regions(parent_id,name) nulls not distinct;
create table if not exists food_diary.visit_regions (
  visit_id uuid primary key references food_diary.visits,
  neighborhood uuid not null references food_diary.regions,
  district uuid not null references food_diary.regions,
  province uuid not null references food_diary.regions
);
revoke all on food_diary.regions,food_diary.visit_regions from public,anon,authenticated;

create or replace function food_diary.snapshot_region()
returns trigger language plpgsql set search_path='' as $$
begin
  insert into food_diary.visit_regions(visit_id,neighborhood,district,province)
    select new.id,n.id,d.id,d.parent_id from food_diary.stores s
    join food_diary.regions n on n.id=s.region_id and n.depth=3
    join food_diary.regions d on d.id=n.parent_id where s.id=new.store_id;
  return new;
end $$;
drop trigger if exists snapshot_region on food_diary.visits;
create trigger snapshot_region after insert on food_diary.visits
  for each row execute function food_diary.snapshot_region();

-- Republishing after settlement cannot add a new score to a closed period.
alter table food_diary.reviews add column if not exists public_since timestamptz;
update food_diary.reviews set public_since=created_at where visibility='public' and public_since is null;
create or replace function food_diary.mark_public()
returns trigger language plpgsql set search_path='' as $$
begin
  if new.visibility='private' then new.public_since:=null;
  elsif tg_op='INSERT' or old.visibility<>'public' then new.public_since:=now();
  end if;
  return new;
end $$;
drop trigger if exists mark_public on food_diary.reviews;
create trigger mark_public before insert or update of visibility on food_diary.reviews
  for each row execute function food_diary.mark_public();
create index if not exists public_visit_scores on food_diary.reviews(visit_id,public_since)
  where visibility='public' and deleted_at is null and hidden_at is null;
create index if not exists verified_dates on food_diary.visits(activity_date,member_id)
  where verification='verified';

create or replace function food_diary.rank_scores(starts date,ends date,region uuid)
returns table(member_id uuid,xp bigint,place bigint)
language sql stable set search_path='' as $$
  with bounds as (select ((ends+2)::timestamp at time zone 'Asia/Seoul') as cutoff),
  points as (
    select v.member_id,sum(l.delta) as xp from food_diary.visits v
    cross join bounds b
    join food_diary.visit_xp_ledger l on l.visit_id=v.id
    left join food_diary.visit_regions a on a.visit_id=v.id
    join food_diary.members m on m.id=v.member_id and m.profile_completed
    where v.verification='verified' and v.activity_date>=starts and v.activity_date<ends
      and (region is null or region in (a.neighborhood,a.district,a.province))
      and not exists(select from food_diary.sanctions x where x.visit_id=v.id and x.kind='revoke_xp'
        and x.overturned_at is null)
      and exists(select from food_diary.visit_xp_ledger g where g.visit_id=v.id
        and g.event_type='gps_bonus' and g.created_at<b.cutoff)
      and exists(select from food_diary.reviews r where r.visit_id=v.id and r.visibility='public'
        and r.deleted_at is null and r.hidden_at is null and r.public_since<b.cutoff)
    group by v.member_id having sum(l.delta)>0
  )
  select p.member_id,p.xp,rank() over(order by p.xp desc) from points p
$$;

create or replace function food_diary.weekly_rank(actor uuid,today date)
returns jsonb language sql stable set search_path='' as $$
  with area as (
    select a.neighborhood id,r.name from food_diary.visits v
      join food_diary.visit_regions a on a.visit_id=v.id
      join food_diary.regions r on r.id=a.neighborhood
    where v.member_id=actor and v.verification='verified'
    order by v.activity_date desc,v.created_at desc,v.id limit 1
  ), week as (select date_trunc('week',today::timestamp)::date as start_day)
  select jsonb_build_object('name',coalesce((select name from area),'전국'),
    'regionId',(select id from area),'rank',(
      select place from week w cross join lateral food_diary.rank_scores(w.start_day,w.start_day+7,(select id from area))
      where member_id=actor))
$$;

create or replace function public.food_diary_regions(parent_input uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name)
    order by name,id),'[]'::jsonb)) from food_diary.regions where parent_id is not distinct from parent_input
$$;

create or replace function public.food_diary_rankings(period_input text,region_input uuid,date_input date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  today date := (now() at time zone 'Asia/Seoul')::date;
  anchor_day date := coalesce(date_input,today);
  starts date := '-infinity';
  ends date := 'infinity';
  stage text;
begin
  if period_input is null or period_input not in ('week','month','all') or not isfinite(anchor_day)
    or anchor_day>today or anchor_day<date '0001-01-01' then raise sqlstate 'PT400'; end if;
  if region_input is not null and not exists(select from food_diary.regions where id=region_input)
    then raise sqlstate 'PT404'; end if;
  if period_input<>'all' then
    starts:=date_trunc(period_input,anchor_day::timestamp)::date;
    ends:=case when period_input='week' then starts+7 else (starts+interval '1 month')::date end;
  end if;
  stage:=case when today<ends then 'open' when today<ends+2 then 'provisional' else 'final' end;
  return jsonb_build_object('updatedAt',now(),'settlement',stage,'entries',(
    select coalesce(jsonb_agg(jsonb_build_object('rank',s.place,'memberId',s.member_id,
      'nickname',m.nickname,'xp',s.xp) order by s.place,s.member_id),'[]'::jsonb)
    from food_diary.rank_scores(starts,ends,region_input) s join food_diary.members m on m.id=s.member_id
    where not food_diary.blocked_pair(auth.uid(),s.member_id)));
end $$;
revoke all on function food_diary.snapshot_region(),food_diary.mark_public(),food_diary.rank_scores(date,date,uuid),
  food_diary.weekly_rank(uuid,date),public.food_diary_regions(uuid),public.food_diary_rankings(text,uuid,date)
  from public,anon,authenticated;
grant execute on function public.food_diary_regions(uuid),public.food_diary_rankings(text,uuid,date) to anon,authenticated;
commit;
