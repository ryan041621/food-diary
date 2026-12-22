begin;
-- Optional after rollout.sql. Only moderated current business locations.
create or replace function public.food_diary_map_stores()
returns jsonb language sql stable security definer set search_path='' as $$
  with verified as materialized (
    select s.id,s.name,s.address,round(l.latitude::numeric,4) lat,round(l.longitude::numeric,4) lon
    from food_diary.stores s join food_diary.store_locations l on l.store_id=s.id
    join lateral (
      select latitude,longitude,region_id from food_diary.location_history
      where store_id=s.id order by version desc limit 1
    ) h on h.latitude=l.latitude and h.longitude=l.longitude and h.region_id=s.region_id
    where s.state='active' and l.latitude between 32 and 39 and l.longitude between 124 and 132
    order by s.id limit 1001
  )
  select jsonb_build_object('stores',coalesce(jsonb_agg(to_jsonb(v) order by v.id),'[]'::jsonb),
    'truncated',(select count(*)>1000 from verified))
  from (select * from verified order by id limit 1000) v
$$;
revoke all on function public.food_diary_map_stores() from public;
grant execute on function public.food_diary_map_stores() to anon,authenticated;
notify pgrst, 'reload schema';
commit;
