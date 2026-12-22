begin;
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

alter table food_diary.food_assets add column if not exists pattern_v1 bit(64);
create index if not exists member_pattern_candidates on food_diary.food_assets(member_id)
  where pattern_v1 is not null;
-- Provision separately. No key is shipped in the migration or returned by RPC.
create table if not exists food_diary.photo_signing (
  singleton boolean primary key default true check (singleton),
  secret text not null check (secret ~ '^[0-9a-f]{64}$')
);
revoke all on food_diary.photo_signing from public, anon, authenticated;

create table if not exists food_diary.review_requests (
  member_id uuid not null references food_diary.members,
  request_key text not null,
  payload jsonb not null,
  result jsonb not null,
  primary key (member_id, request_key)
);

create or replace function public.food_diary_save_review(
  visit_input uuid, menu_input uuid, photo_input uuid, hash_input text, proof_input text,
  stars_input numeric, body_input text, visibility_input text, key_input text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  owner_id uuid := food_diary.active_uid();
  store uuid;
  signing_key text;
  pattern text;
  signature text:=proof_input;
  previous food_diary.review_requests%rowtype;
  payload_json jsonb;
  result_json jsonb;
  review_id uuid;
begin
  if owner_id is null then raise sqlstate 'PT401'; end if;
  if photo_input is null or hash_input is null or hash_input !~ '^[0-9a-f]{64}$'
    or stars_input is null or stars_input not between 1 and 5 or stars_input <> trunc(stars_input)
    or length(body_input) > 1000 or visibility_input is null or visibility_input not in ('private','public')
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  select secret into signing_key from food_diary.photo_signing;
  if signing_key is null then raise sqlstate 'PT503'; end if;
  if proof_input ~ '^[01]{64}:[a-f0-9]{64}$' then
    pattern:=split_part(proof_input,':',1);
    signature:=split_part(proof_input,':',2);
  end if;
  if signature is distinct from encode(extensions.hmac(
      owner_id::text || ':' || photo_input::text || ':' || hash_input || coalesce(':'||pattern,''), signing_key, 'sha256'), 'hex')
    then raise sqlstate 'PT403'; end if;
  select store_id into store from food_diary.visits where id = visit_input and member_id = owner_id for update;
  if not found then raise sqlstate 'PT404'; end if;
  payload_json := jsonb_build_array(visit_input,menu_input,photo_input,hash_input,stars_input,body_input,visibility_input);
  select * into previous from food_diary.review_requests where member_id = owner_id and request_key = key_input;
  if found then
    if previous.payload <> payload_json then raise sqlstate 'PT409'; end if;
    return previous.result;
  end if;
  if not exists(select from food_diary.menus where id = menu_input and store_id = store)
    then raise sqlstate 'PT400'; end if;
  -- Visits created by older clients used the diary date even for general visits.
  -- Preserve all issued slots and verified activity dates.
  update food_diary.visits v set activity_date = (v.created_at at time zone 'Asia/Seoul')::date
    where v.id = visit_input and v.verification = 'general' and v.created_at is not null
      and v.activity_date <> (v.created_at at time zone 'Asia/Seoul')::date
      and not exists(select from food_diary.visit_xp_slots s where s.visit_id=v.id);
  insert into food_diary.food_assets(id,member_id,storage_key,sha256,pattern_v1)
    values(photo_input,owner_id,'food/' || owner_id || '/' || photo_input || '.png',hash_input,pattern::bit(64));
  insert into food_diary.reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,body,visibility)
    values(owner_id,store,visit_input,menu_input,photo_input,stars_input,body_input,visibility_input)
    returning id into review_id;
  select jsonb_build_object('id',review_id,'xpGranted',granted,'xpStatus',status) into result_json
    from food_diary.award_visit_xp(visit_input,owner_id);
  result_json := result_json || jsonb_build_object('missionXp',food_diary.credit_record_missions(owner_id,(now() at time zone 'Asia/Seoul')::date));
  insert into food_diary.review_requests values(owner_id,key_input,payload_json,result_json);
  return result_json;
exception when unique_violation then raise sqlstate 'PT409';
end
$$;

create or replace function public.food_diary_visit_reviews(visit_input uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('items',coalesce((
    select jsonb_agg(jsonb_build_object('id',r.id,'menuName',m.name,'stars',r.stars,
      'body',r.body,'visibility',r.visibility,'foodUploadId',r.food_asset_id)
      order by r.created_at desc,r.id)
    from food_diary.reviews r join food_diary.menus m on m.id = r.menu_id
    where r.visit_id = v.id and r.member_id = food_diary.active_uid() and r.deleted_at is null
  ),'[]'::jsonb)) from food_diary.visits v where v.id = visit_input and v.member_id = food_diary.active_uid()
$$;

create or replace function public.food_diary_change_review(review_input uuid, action_input text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if action_input is null or action_input not in ('private','public','delete') then raise sqlstate 'PT400'; end if;
  update food_diary.reviews set
    visibility = case when action_input = 'delete' then 'private' else action_input end,
    deleted_at = case when action_input = 'delete' then now() end
    where member_id = food_diary.active_uid() and id = review_input and deleted_at is null;
  if not found then raise sqlstate 'PT404'; end if;
  return jsonb_build_object('id',review_input);
end
$$;
revoke all on function public.food_diary_save_review(uuid,uuid,uuid,text,text,numeric,text,text,text),
  public.food_diary_visit_reviews(uuid),public.food_diary_change_review(uuid,text) from public,anon;
grant execute on function public.food_diary_save_review(uuid,uuid,uuid,text,text,numeric,text,text,text),
  public.food_diary_visit_reviews(uuid),public.food_diary_change_review(uuid,text) to authenticated;
-- Only the author's live reviews authorize the private photo route.
create or replace function public.food_diary_photo_owner(photo_input uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select member_id from food_diary.reviews
  where member_id = food_diary.active_uid() and food_asset_id = photo_input and deleted_at is null
$$;
revoke all on function public.food_diary_photo_owner(uuid) from public, anon;
grant execute on function public.food_diary_photo_owner(uuid) to authenticated;
commit;
