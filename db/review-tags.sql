-- DEV-092. Apply after photo-pilot.sql and diary-update.sql. Safe to repeat.
begin;

-- Remember the original selection separately: editing a review must never
-- change the outcome of a retry of its creation request.
alter table food_diary.review_requests add column if not exists initial_tags text[];

create or replace function food_diary.review_tag_options()
returns text[] language sql immutable set search_path='' as $$
  select array['맛있어요','양이 넉넉해요','가성비가 좋아요','친절해요','깔끔해요','또 가고 싶어요']
$$;
create or replace function food_diary.valid_review_tags(t text[])
returns boolean language sql immutable set search_path='' as $$
  select t is not null and (cardinality(t)=0 or array_ndims(t)=1)
    and t <@ food_diary.review_tag_options()
    and cardinality(t)=(select count(distinct tag) from unnest(t) tag)
$$;
revoke all on function food_diary.review_tag_options(),food_diary.valid_review_tags(text[])
  from public,anon,authenticated;

-- Keep the existing photo signature, membership, menu, XP and request checks.
-- All writes are in the same transaction and use the same visit lock.
create or replace function public.food_diary_save_tagged_review(
  visit_input uuid,menu_input uuid,photo_input uuid,hash_input text,proof_input text,
  stars_input numeric,body_input text,visibility_input text,key_input text,
  tags_input text[],pilot_input boolean
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  original text[];
  replay boolean;
  result_json jsonb;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if pilot_input is null or not food_diary.valid_review_tags(tags_input)
    then raise sqlstate 'PT400'; end if;
  perform 1 from food_diary.visits where id=visit_input and member_id=actor for update;
  if not found then raise sqlstate 'PT404'; end if;
  select initial_tags into original from food_diary.review_requests
    where member_id=actor and request_key=key_input;
  replay:=found;
  if replay and coalesce(original,'{}'::text[]) is distinct from tags_input
    then raise sqlstate 'PT409'; end if;
  if pilot_input then
    result_json:=public.food_diary_pilot_save_review(visit_input,menu_input,photo_input,
      hash_input,proof_input,stars_input,body_input,visibility_input,key_input);
  else
    result_json:=public.food_diary_save_review(visit_input,menu_input,photo_input,
      hash_input,proof_input,stars_input,body_input,visibility_input,key_input);
  end if;
  if not replay then
    update food_diary.reviews set tags=tags_input
      where id=(result_json->>'id')::uuid and member_id=actor;
    update food_diary.review_requests set initial_tags=tags_input
      where member_id=actor and request_key=key_input;
  end if;
  return result_json;
end $$;

create or replace function public.food_diary_edit_tagged_review(
  review_input uuid,stars_input numeric,body_input text,old_stars numeric,old_body text,
  tags_input text[],old_tags text[]
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  r food_diary.reviews;
  result_json jsonb;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if not food_diary.valid_review_tags(tags_input) or not food_diary.valid_review_tags(old_tags)
    then raise sqlstate 'PT400'; end if;
  select * into r from food_diary.reviews where id=review_input
    and member_id=actor and deleted_at is null for update;
  if not found then raise sqlstate 'PT404'; end if;
  if (r.stars,r.body,r.tags) is distinct from (stars_input,body_input,tags_input)
     and (r.stars,r.body,r.tags) is distinct from (old_stars,old_body,old_tags)
    then raise sqlstate 'PT409'; end if;
  result_json:=public.food_diary_edit_review(review_input,stars_input,body_input,old_stars,old_body);
  if r.tags is distinct from tags_input then
    update food_diary.reviews set tags=tags_input where id=r.id;
  end if;
  return result_json;
end $$;
revoke all on function
  public.food_diary_save_tagged_review(uuid,uuid,uuid,text,text,numeric,text,text,text,text[],boolean),
  public.food_diary_edit_tagged_review(uuid,numeric,text,numeric,text,text[],text[])
  from public,anon;
grant execute on function
  public.food_diary_save_tagged_review(uuid,uuid,uuid,text,text,numeric,text,text,text,text[],boolean),
  public.food_diary_edit_tagged_review(uuid,numeric,text,numeric,text,text[],text[])
  to authenticated;

-- Returning options in the owner-only response enables the controls only
-- after this transaction commits. Preserve the existing GPS availability.
create or replace function public.food_diary_visit_reviews(visit_input uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('tagOptions',food_diary.review_tag_options(),
    'verification',v.verification,'gpsStatus',
    case
      when v.verification<>'general' or exists(select from food_diary.revisit_decisions d where d.visit_id=v.id) then 'closed'
      when v.recorded_date<>(now() at time zone 'Asia/Seoul')::date or v.activity_date<>v.recorded_date then 'not_today'
      when not exists(select from food_diary.store_locations l join food_diary.stores s on s.id=l.store_id
        where l.store_id=v.store_id and s.state='active') then 'no_location'
      else 'ready' end,
    'items',coalesce((
    select jsonb_agg(jsonb_build_object('id',r.id,'menuName',m.name,'stars',r.stars,
      'tags',r.tags,'body',r.body,'visibility',r.visibility,'foodUploadId',r.food_asset_id)
      order by r.created_at desc,r.id)
    from food_diary.reviews r join food_diary.menus m on m.id = r.menu_id
    where r.visit_id = v.id and r.member_id = food_diary.active_uid() and r.deleted_at is null
  ),'[]'::jsonb)) from food_diary.visits v where v.id = visit_input and v.member_id = food_diary.active_uid()
$$;

revoke all on function public.food_diary_visit_reviews(uuid) from public,anon;
grant execute on function public.food_diary_visit_reviews(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
