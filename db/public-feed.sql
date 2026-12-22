begin;
alter table food_diary.reviews add column if not exists hidden_at timestamptz;
alter table food_diary.stores add column if not exists region_id uuid;
create index if not exists review_feed_order on food_diary.reviews(created_at desc,id desc)
  where deleted_at is null and hidden_at is null and visibility='public';

create table if not exists food_diary.follows (
  follower uuid not null references food_diary.members,
  followed uuid not null references food_diary.members,
  primary key(follower,followed), check(follower<>followed)
);
create table if not exists food_diary.likes (
  review_id uuid not null references food_diary.reviews,
  member_id uuid not null references food_diary.members,
  primary key(review_id,member_id)
);
create table if not exists food_diary.comments (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity unique,
  member_id uuid not null references food_diary.members,
  review_id uuid not null references food_diary.reviews,
  body text not null check(length(trim(body)) between 1 and 500),
  request_key text not null,
  created_at timestamptz not null default now(),
  hidden_at timestamptz,
  unique(member_id,request_key)
);
create index if not exists comments_by_review on food_diary.comments(review_id,seq desc) where hidden_at is null;
create table if not exists food_diary.reports (
  id uuid primary key default gen_random_uuid(),
  reporter uuid not null references food_diary.members,
  entity_type text not null check(entity_type in ('review','member','comment','store','menu')),
  entity_id uuid not null,
  reason text not null check(length(trim(reason)) between 1 and 1000),
  request_key text not null,
  status text not null default 'pending' check(status in ('pending','closed')),
  created_at timestamptz not null default now(),
  unique(reporter,request_key)
);
revoke all on food_diary.follows,food_diary.likes,food_diary.comments,food_diary.reports from public,anon,authenticated;

create table if not exists food_diary.blocks (
  blocker uuid not null references food_diary.members,
  blocked uuid not null references food_diary.members,
  primary key(blocker,blocked),
  check(blocker<>blocked)
);
revoke all on food_diary.blocks from public,anon,authenticated;

create or replace function food_diary.blocked_pair(a uuid,b uuid)
returns boolean language sql stable set search_path='' as $$
  select exists(select from food_diary.blocks where (blocker=a and blocked=b) or (blocker=b and blocked=a))
$$;
revoke all on function food_diary.blocked_pair(uuid,uuid) from public,anon,authenticated;

create or replace function public.food_diary_block(member_input uuid, enabled_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid := food_diary.active_uid();
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if member_input is null or actor=member_input or enabled_input is null then raise sqlstate 'PT400'; end if;
  perform pg_advisory_xact_lock(hashtext(least(actor,member_input)::text),hashtext(greatest(actor,member_input)::text));
  if enabled_input then
    if not exists(select from food_diary.members where id=actor and profile_completed)
      or not exists(select from food_diary.members where id=member_input and profile_completed)
      then raise sqlstate 'PT404'; end if;
    insert into food_diary.blocks values(actor,member_input) on conflict do nothing;
    delete from food_diary.follows where (follower=actor and followed=member_input)
      or (follower=member_input and followed=actor);
    delete from food_diary.likes l using food_diary.reviews r where l.review_id=r.id and
      ((l.member_id=actor and r.member_id=member_input) or (l.member_id=member_input and r.member_id=actor));
  else
    delete from food_diary.blocks where blocker=actor and blocked=member_input;
  end if;
  return '{}'::jsonb;
end
$$;

create or replace function public.food_diary_blocks()
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,'nickname',m.nickname) order by m.nickname,m.id),'[]'::jsonb))
  from food_diary.blocks b join food_diary.members m on m.id=b.blocked where b.blocker=food_diary.active_uid()
$$;

-- Feed, detail and photo requests use this single visibility check.
create or replace function public.food_diary_feed(review_input uuid, region_input uuid, cursor_input text, query_input text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  cursor_time timestamptz;
  cursor_id uuid;
  term text := lower(trim(coalesce(query_input,'')));
begin
  if length(term)>120 then raise sqlstate 'PT400'; end if;
  if cursor_input is not null then
    if length(cursor_input)>100 or split_part(cursor_input,'|',3)<>'' then raise sqlstate 'PT400'; end if;
    begin
      cursor_time := split_part(cursor_input,'|',1)::timestamptz;
      cursor_id := split_part(cursor_input,'|',2)::uuid;
    exception when data_exception then raise sqlstate 'PT400';
    end;
  end if;
  return (
    with page as (
      select r.id,r.created_at,jsonb_strip_nulls(jsonb_build_object(
        'id',r.id,'memberId',m.id,'nickname',m.nickname,'storeId',s.id,'storeName',s.name,
        'menuId',u.id,'menuName',u.name,'stars',r.stars,'tags',r.tags,'body',r.body,
        'liked',exists(select from food_diary.likes l where l.review_id=r.id and l.member_id=food_diary.active_uid()),
        'likeCount',(select count(*) from food_diary.likes l where l.review_id=r.id
          and not food_diary.blocked_pair(food_diary.active_uid(),l.member_id)),
        'following',exists(select from food_diary.follows f where f.follower=food_diary.active_uid() and f.followed=m.id),
        'visibility','public','foodUploadId',r.food_asset_id,'createdAt',r.created_at
      )) as item
      from food_diary.reviews r join food_diary.members m on m.id=r.member_id
      join food_diary.stores s on s.id=r.store_id join food_diary.menus u on u.id=r.menu_id
      where r.deleted_at is null and r.hidden_at is null and r.visibility='public' and m.profile_completed
        and not food_diary.blocked_pair(food_diary.active_uid(),r.member_id)
        and (review_input is null or r.id=review_input)
        and (region_input is null or s.region_id=region_input)
        and (term='' or strpos(lower(m.nickname),term)>0 or strpos(lower(s.name),term)>0
          or strpos(lower(u.name),term)>0 or strpos(lower(s.address),term)>0)
        and (cursor_id is null or (r.created_at,r.id)<(cursor_time,cursor_id))
      order by r.created_at desc,r.id desc limit 21
    ), shown as (select * from page order by created_at desc,id desc limit 20)
    select jsonb_build_object('items',coalesce(jsonb_agg(item order by created_at desc,id desc),'[]'::jsonb),
      'nextCursor',case when (select count(*) from page)>20 then
        (select created_at::text || '|' || id::text from shown order by created_at,id limit 1) end)
    from shown
  );
end
$$;
revoke all on function public.food_diary_feed(uuid,uuid,text,text) from public;
grant execute on function public.food_diary_feed(uuid,uuid,text,text) to anon,authenticated;
revoke all on function public.food_diary_block(uuid,boolean),public.food_diary_blocks() from public,anon;
grant execute on function public.food_diary_block(uuid,boolean),public.food_diary_blocks() to authenticated;
commit;
