begin;
create or replace function food_diary.visible_author(review_input uuid)
returns uuid language sql stable set search_path='' as $$
  select (public.food_diary_feed(review_input,null,null,null)->'items'->0->>'memberId')::uuid
    where review_input is not null
$$;
revoke all on function food_diary.visible_author(uuid) from public,anon,authenticated;

create or replace function public.food_diary_react(kind_input text,target_input uuid,enabled_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  other uuid;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if target_input is null or enabled_input is null or kind_input is null or kind_input not in ('follow','like')
    then raise sqlstate 'PT400'; end if;
  if not exists(select from food_diary.members where id=actor and profile_completed) then raise sqlstate 'PT403'; end if;
  if kind_input='follow' then
    if target_input=actor then raise sqlstate 'PT400'; end if;
    other:=target_input;
  else
    select member_id into other from food_diary.reviews where id=target_input for share;
    if not found then raise sqlstate 'PT404'; end if;
  end if;
  perform pg_advisory_xact_lock(hashtext(least(actor,other)::text),hashtext(greatest(actor,other)::text));
  if kind_input='follow' then
    if enabled_input then
      if food_diary.blocked_pair(actor,other) or not exists(select from food_diary.members where id=other and profile_completed)
        then raise sqlstate 'PT404'; end if;
      insert into food_diary.follows values(actor,other) on conflict do nothing;
    else
      delete from food_diary.follows where follower=actor and followed=other;
    end if;
  elsif enabled_input then
    if food_diary.visible_author(target_input) is null then raise sqlstate 'PT404'; end if;
    insert into food_diary.likes values(target_input,actor) on conflict do nothing;
  else
    delete from food_diary.likes where review_id=target_input and member_id=actor;
  end if;
  return '{}'::jsonb;
end
$$;

create or replace function public.food_diary_comments(review_input uuid,cursor_input text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  author uuid := food_diary.visible_author(review_input);
begin
  if author is null then raise sqlstate 'PT404'; end if;
  if cursor_input is not null and cursor_input !~ '^[1-9][0-9]{0,17}$' then raise sqlstate 'PT400'; end if;
  return (
    with page as (
      select c.seq,jsonb_build_object('id',c.id,'memberId',c.member_id,'nickname',m.nickname,'body',c.body) item
      from food_diary.comments c join food_diary.members m on m.id=c.member_id
      where c.review_id=review_input and c.hidden_at is null and (cursor_input is null or c.seq<cursor_input::bigint)
        and not food_diary.blocked_pair(food_diary.active_uid(),c.member_id)
        and not food_diary.blocked_pair(author,c.member_id)
      order by c.seq desc limit 21
    ), shown as (select * from page order by seq desc limit 20)
    select jsonb_build_object('items',coalesce(jsonb_agg(item order by seq desc),'[]'::jsonb),
      'nextCursor',case when (select count(*) from page)>20 then min(seq)::text end) from shown
  );
end
$$;

create or replace function public.food_diary_comment(review_input uuid,body_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  saved food_diary.comments;
  nickname_value text;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if body_input is null or length(trim(body_input)) not between 1 and 500 or body_input !~ '[^[:space:]]'
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  select nickname into nickname_value from food_diary.members where id=actor and profile_completed;
  if not found then raise sqlstate 'PT403'; end if;
  perform 1 from food_diary.reviews where id=review_input for share;
  if food_diary.visible_author(review_input) is null then raise sqlstate 'PT404'; end if;
  insert into food_diary.comments(member_id,review_id,body,request_key)
    values(actor,review_input,trim(body_input),key_input)
    on conflict(member_id,request_key) do nothing returning * into saved;
  if not found then
    select * into strict saved from food_diary.comments where member_id=actor and request_key=key_input;
    if saved.review_id<>review_input or saved.body<>trim(body_input) then raise sqlstate 'PT409'; end if;
    if saved.hidden_at is not null then raise sqlstate 'PT404'; end if;
  end if;
  return jsonb_build_object('id',saved.id,'memberId',actor,'nickname',nickname_value,'body',saved.body);
end
$$;

create or replace function public.food_diary_report(kind_input text,target_input uuid,reason_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  saved food_diary.reports;
  allowed boolean;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if target_input is null or reason_input is null or length(trim(reason_input)) not between 1 and 1000
    or reason_input !~ '[^[:space:]]' or key_input is null or length(key_input) not between 16 and 128
    then raise sqlstate 'PT400'; end if;
  if not exists(select from food_diary.members where id=actor and profile_completed) then raise sqlstate 'PT403'; end if;
  case kind_input
    when 'review' then allowed:=food_diary.visible_author(target_input) is not null;
    when 'comment' then allowed:=exists(select from food_diary.comments c
      where c.id=target_input and c.hidden_at is null and not food_diary.blocked_pair(actor,c.member_id)
        and food_diary.visible_author(c.review_id) is not null
        and not food_diary.blocked_pair(food_diary.visible_author(c.review_id),c.member_id));
    when 'member' then allowed:=exists(select from food_diary.members where id=target_input
      and profile_completed and not food_diary.blocked_pair(actor,target_input));
    when 'store' then allowed:=exists(select from food_diary.stores where id=target_input);
    when 'menu' then allowed:=exists(select from food_diary.menus where id=target_input);
    else raise sqlstate 'PT400';
  end case;
  if not allowed then raise sqlstate 'PT404'; end if;
  insert into food_diary.reports(reporter,entity_type,entity_id,reason,request_key)
    values(actor,kind_input,target_input,trim(reason_input),key_input)
    on conflict(reporter,request_key) do nothing returning * into saved;
  if not found then
    select * into strict saved from food_diary.reports where reporter=actor and request_key=key_input;
    if saved.entity_type<>kind_input or saved.entity_id<>target_input or saved.reason<>trim(reason_input)
      then raise sqlstate 'PT409'; end if;
  end if;
  return jsonb_build_object('id',saved.id,'status',saved.status);
end
$$;
revoke all on function public.food_diary_comments(uuid,text) from public;
grant execute on function public.food_diary_comments(uuid,text) to anon,authenticated;
revoke all on function public.food_diary_react(text,uuid,boolean),public.food_diary_comment(uuid,text,text),
  public.food_diary_report(text,uuid,text,text) from public,anon;
grant execute on function public.food_diary_react(text,uuid,boolean),public.food_diary_comment(uuid,text,text),
  public.food_diary_report(text,uuid,text,text) to authenticated;
commit;
