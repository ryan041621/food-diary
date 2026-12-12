begin;
alter table food_diary.members
  add column if not exists profile_completed boolean not null default false,
  add column if not exists favorite_food text check (length(favorite_food) between 1 and 80),
  add column if not exists activity_region text check (length(activity_region) between 1 and 80),
  add column if not exists region_id uuid;

-- Only a database operator assigns roles. No default accounts.
create table if not exists food_diary.staff (
  member_id uuid primary key references food_diary.members,
  role text not null check(role in ('auditor','moderator'))
);
revoke all on food_diary.staff from public,anon,authenticated;

create or replace function public.food_diary_profile()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  actor uuid := food_diary.active_uid();
  profile jsonb;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  select jsonb_strip_nulls(jsonb_build_object('id',id,'nickname',nickname,'favoriteFood',favorite_food,
    'activityRegion',activity_region,'regionId',region_id,
    'moderationRole',(select role from food_diary.staff where member_id=actor)))
    into profile from food_diary.members where id=actor and profile_completed;
  return coalesce(profile,jsonb_build_object('needsNickname',true));
end
$$;

create or replace function public.food_diary_put_profile(
  nickname_input text, favorite_input text, region_input text, region_id_input uuid
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := food_diary.active_uid();
  chosen text := trim(nickname_input);
  food text := nullif(trim(favorite_input),'');
  region text := nullif(trim(region_input),'');
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if chosen is null or length(chosen) not between 1 and 30 or chosen !~ '[^[:space:]]'
    or length(food)>80 or length(region)>80
    or concat(chosen,food,region) ~ '[[:cntrl:]]' then raise sqlstate 'PT400'; end if;
  insert into food_diary.members(id,nickname,profile_completed,favorite_food,activity_region,region_id)
    values(actor,chosen,true,food,region,region_id_input)
    on conflict(id) do update set nickname=excluded.nickname,profile_completed=true,
      favorite_food=excluded.favorite_food,activity_region=excluded.activity_region,region_id=excluded.region_id;
  return public.food_diary_profile();
end
$$;
revoke all on function public.food_diary_profile(),public.food_diary_put_profile(text,text,text,uuid)
  from public,anon;
grant execute on function public.food_diary_profile(),public.food_diary_put_profile(text,text,text,uuid)
  to authenticated;
commit;
