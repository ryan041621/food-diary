-- Optional limited photo trial, after phase2.sql. No bucket or new subscription.
-- The public fingerprint below is SHA-256 of a random Worker-only token.
begin;
create or replace function food_diary.pilot_token() returns text
language plpgsql stable set search_path='' as $$
declare k text:=nullif(current_setting('request.headers',true),'')::jsonb->>'x-diary-pilot';
begin
  if k is null or length(k)<>64 or encode(sha256(convert_to(k,'UTF8')),'hex')<>
    'fe0c58c08c8bc7f54347601ad19abcae9cccb7e225a9244fd47ff4a2232029a8' then raise sqlstate 'PT403'; end if;
  return k;
end $$;
revoke all on function food_diary.pilot_token() from public,anon,authenticated;

create table if not exists food_diary.pilot_objects(
  path text primary key, owner_id uuid not null references food_diary.members,
  photo_id uuid not null, kind text not null check(kind in ('food','receipt','menu')),
  pixels bytea not null check(octet_length(pixels) between 1 and 1600000),
  digest text not null, pattern text, created_at timestamptz not null default now()
);
revoke all on food_diary.pilot_objects from public,anon,authenticated;
alter table food_diary.pilot_objects enable row level security;
create index if not exists pilot_by_member on food_diary.pilot_objects(owner_id);

-- This RPC is called only by the Worker after enforcing the existing photo
-- owner/public review policy. The anon role alone cannot read or write files.
create or replace function public.food_diary_pilot_object(op text, object_path text, image_input text, pattern_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  obj food_diary.pilot_objects;
  actor uuid;
  image_bytes bytea;
  total bigint;
  personal bigint;
  amount integer;
begin
  perform food_diary.pilot_token();
  if op='ready' then return jsonb_build_object('ready',not exists(select from food_diary.photo_signing)); end if;
  if op is null or op not in ('get','head','put') or object_path is null or
    object_path !~ '^(food|menu|receipt)/([a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}/)[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}[.]png$'
    then raise sqlstate 'PT400'; end if;
  if op='put' then
    actor:=food_diary.active_uid();
    if actor is null or actor<>split_part(object_path,'/',2)::uuid then raise sqlstate 'PT403'; end if;
    if image_input is null or length(image_input)>2133336 or pattern_input !~ '^[01]{64}$' then raise sqlstate 'PT400'; end if;
    image_bytes:=decode(image_input,'base64');
    if octet_length(image_bytes)>1600000 then raise sqlstate 'PT413'; end if;
    if substring(image_bytes from 1 for 8)<>decode('89504e470d0a1a0a','hex') then raise sqlstate 'PT400'; end if;
    perform pg_advisory_xact_lock(73192,1);
    -- Retire abandoned uploads after 24 hours on subsequent uploads.
    for obj in select * from food_diary.pilot_objects where created_at<now()-interval '24 hours' loop
      perform pg_advisory_xact_lock(48733,hashtext(obj.path));
      if not exists(select from food_diary.food_assets where id=obj.photo_id and member_id=obj.owner_id)
        and not exists(select from food_diary.receipts where id=obj.photo_id and member_id=obj.owner_id)
        and not exists(select from food_diary.menu_boards where id=obj.photo_id) then
        insert into food_diary.retired_objects(fingerprint) values(sha256(convert_to(obj.path,'UTF8'))) on conflict do nothing;
        delete from food_diary.pilot_objects where path=obj.path;
      end if;
    end loop;
    if exists(select from food_diary.retired_objects where fingerprint=sha256(convert_to(object_path,'UTF8'))) then raise sqlstate 'PT409'; end if;
    if exists(select from food_diary.pilot_objects where path=object_path) then return jsonb_build_object('created',false); end if;
    select sum(octet_length(pixels)),sum(octet_length(pixels)) filter(where owner_id=actor),count(*)
      into total,personal,amount from food_diary.pilot_objects;
    if coalesce(total,0)+octet_length(image_bytes)>33554432 or coalesce(personal,0)+octet_length(image_bytes)>12582912
       or amount>=300 then raise sqlstate 'PT413'; end if;
    insert into food_diary.pilot_objects(path,owner_id,photo_id,kind,pixels,digest,pattern)
      values(object_path,actor,left(split_part(object_path,'/',3),36)::uuid,split_part(object_path,'/',1),
        image_bytes,encode(sha256(image_bytes),'hex'),pattern_input);
    return jsonb_build_object('created',true);
  end if;
  select * into obj from food_diary.pilot_objects where path=object_path;
  if not found then return null; end if;
  if op='head' then
    if obj.owner_id is distinct from food_diary.active_uid() then raise sqlstate 'PT403'; end if;
    return jsonb_build_object('sha256',obj.digest,'pattern',obj.pattern);
  end if;
  return jsonb_build_object('image',encode(obj.pixels,'base64'));
end $$;
revoke all on function public.food_diary_pilot_object(text,text,text,text) from public;
grant execute on function public.food_diary_pilot_object(text,text,text,text) to anon,authenticated;

create or replace function food_diary.erase_pilot() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_table_name='withdrawals' then
    delete from food_diary.pilot_objects where owner_id=new.member_id;
  elsif tg_table_name='receipts' then
    delete from food_diary.pilot_objects where kind='receipt' and owner_id=new.member_id and photo_id=new.id;
  else
    delete from food_diary.pilot_objects where kind='food' and owner_id=new.member_id and photo_id=new.food_asset_id;
  end if;
  return new;
end $$;
revoke all on function food_diary.erase_pilot() from public,anon,authenticated;
create or replace trigger erase_pilot after insert on food_diary.withdrawals
  for each row execute function food_diary.erase_pilot();
create or replace trigger erase_pilot after update of retired_at on food_diary.receipts
  for each row when (new.retired_at is not null) execute function food_diary.erase_pilot();
create or replace trigger erase_pilot after update of deleted_at on food_diary.reviews
  for each row when (new.deleted_at is not null) execute function food_diary.erase_pilot();

-- Optimistic edits cannot move the menu, replace evidence or grant XP.
create or replace function public.food_diary_edit_review(review_input uuid,stars_input numeric,body_input text,
  old_stars numeric,old_body text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=food_diary.active_uid(); r food_diary.reviews;
begin
 if actor is null then raise sqlstate 'PT401'; end if;
 if stars_input is null or stars_input not between 1 and 5 or stars_input<>trunc(stars_input)
   or length(body_input)>1000 then raise sqlstate 'PT400'; end if;
 select * into r from food_diary.reviews where id=review_input and member_id=actor and deleted_at is null for update;
 if not found then raise sqlstate 'PT404'; end if;
 if r.hidden_at is not null or (r.visibility='public' and exists(select from food_diary.sanctions where
    member_id=actor and kind='restrict' and overturned_at is null and expires_at>now())) then raise sqlstate 'PT423'; end if;
 if (r.stars,r.body) is distinct from (stars_input,body_input) then
   if (r.stars,r.body) is distinct from (old_stars,old_body) then raise sqlstate 'PT409'; end if;
   update food_diary.reviews set stars=stars_input,body=body_input where id=r.id;
 end if;
 return jsonb_build_object('id',r.id);
end $$;
revoke all on function public.food_diary_edit_review(uuid,numeric,text,numeric,text) from public,anon;
grant execute on function public.food_diary_edit_review(uuid,numeric,text,numeric,text) to authenticated;

-- Separate signed photo operations keep direct store registration and R2 policy unchanged.

create or replace function public.food_diary_pilot_save_review(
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
  signing_key:=food_diary.pilot_token();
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
revoke all on function public.food_diary_pilot_save_review(uuid,uuid,uuid,text,text,numeric,text,text,text) from public,anon;
grant execute on function public.food_diary_pilot_save_review(uuid,uuid,uuid,text,text,numeric,text,text,text) to authenticated;

create or replace function public.food_diary_pilot_submit_board(store_input uuid,name_input text,
  price_input integer,boards_input jsonb,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  prior food_diary.menu_candidates;
  candidate uuid;
  signing_key text;
  board jsonb;
  ids uuid[]:='{}';
  uploaded uuid;
  digest text;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if coalesce(length(trim(name_input)),0) not between 1 and 120 or price_input<0
    or coalesce(length(key_input),0) not between 16 and 128
    or jsonb_typeof(boards_input) is distinct from 'array' then raise sqlstate 'PT400'; end if;
  if jsonb_array_length(boards_input)>6 then raise sqlstate 'PT400'; end if;
  perform 1 from food_diary.members where id=actor and profile_completed for no key update;
  if not found then raise sqlstate 'PT403'; end if;
  if not exists(select from food_diary.stores where id=store_input) then raise sqlstate 'PT404'; end if;
  signing_key:=food_diary.pilot_token();
  for board in select value from jsonb_array_elements(boards_input) loop
    uploaded:=(board->>'id')::uuid;
    digest:=board->>'hash_input';
    if uploaded is null or uploaded=any(ids) or digest is null or digest !~ '^[a-f0-9]{64}$'
      then raise sqlstate 'PT400'; end if;
    if signing_key is null or (board->>'proof_input') is distinct from encode(extensions.hmac(
      'menu:'||actor||':'||uploaded||':'||digest,signing_key,'sha256'),'hex') then raise sqlstate 'PT403'; end if;
    ids:=array_append(ids,uploaded);
  end loop;
  select * into prior from food_diary.menu_candidates where contributor_id=actor and request_key=key_input;
  if found then
    if (prior.store_id,prior.name,prior.price_krw) is distinct from (store_input,trim(name_input),price_input)
      or ids<>array(select id from food_diary.menu_boards where candidate_id=prior.id order by position)
      then raise sqlstate 'PT409'; end if;
    candidate:=prior.id;
  else
    if exists(select from food_diary.sanctions where member_id=actor and kind='restrict'
      and overturned_at is null and expires_at>now()) then raise sqlstate 'PT423'; end if;
    perform pg_advisory_xact_lock(hashtext(store_input::text),hashtext(lower(trim(name_input))));
    if exists(select from food_diary.menu_candidates c where c.store_id=store_input and c.contributor_id=actor
      and lower(trim(c.name))=lower(trim(name_input)) and c.price_krw is not distinct from price_input
      and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id)) then raise sqlstate 'PT409'; end if;
    insert into food_diary.menu_candidates(store_id,contributor_id,name,price_krw,request_key)
      values(store_input,actor,trim(name_input),price_input,key_input) returning id into candidate;
    insert into food_diary.menu_boards(id,candidate_id,position,sha256)
      select (item->>'id')::uuid,candidate,seq,item->>'hash_input'
      from jsonb_array_elements(boards_input) with ordinality as t(item,seq);
  end if;
  return jsonb_build_object('id',candidate,'status',coalesce((select case when approved then 'accepted'
    else 'rejected' end from food_diary.menu_decisions where candidate_id=candidate),'pending'));
exception when unique_violation then raise sqlstate 'PT409';
  when invalid_text_representation then raise sqlstate 'PT400';
end $$;
revoke all on function public.food_diary_pilot_submit_board(uuid,text,integer,jsonb,text) from public,anon;
grant execute on function public.food_diary_pilot_submit_board(uuid,text,integer,jsonb,text) to authenticated;

create or replace function public.food_diary_pilot_edit_expense(visit_input uuid,version_input integer,
  patch_input jsonb,hash_input text,proof_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  v food_diary.visits;
  previous uuid;
  chosen uuid;
  paid integer;
  signing_key text;

begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if version_input is null or version_input<0 or jsonb_typeof(patch_input) is distinct from 'object'
    or patch_input='{}'::jsonb or (patch_input-'paidKrw'-'receiptUploadId')<>'{}'::jsonb
    then raise sqlstate 'PT400'; end if;
  select * into v from food_diary.visits where id=visit_input and member_id=actor for update;
  if not found then raise sqlstate 'PT404'; end if;
  select id into previous from food_diary.receipts where visit_id=v.id and member_id=actor and retired_at is null;
  chosen:=previous;
  paid:=v.paid_krw;
  if patch_input?'paidKrw' then
    if jsonb_typeof(patch_input->'paidKrw') not in ('number','null') then raise sqlstate 'PT400'; end if;
    paid:=(patch_input->>'paidKrw')::integer;
    if paid<0 then raise sqlstate 'PT400'; end if;
  end if;
  if patch_input?'receiptUploadId' then chosen:=(patch_input->>'receiptUploadId')::uuid; end if;
  -- A lost response can be retried without overwriting an intervening edit.
  if (paid,chosen) is not distinct from (v.paid_krw,previous) then
    return food_diary.expense_response(v.id);
  end if;
  if version_input<>v.expense_version then raise sqlstate 'PT409'; end if;
  if chosen is distinct from previous then
    if previous is not null then
      update food_diary.receipts set retired_at=now() where member_id=actor and id=previous;

    end if;
    if chosen is not null then
      signing_key:=food_diary.pilot_token();
      if signing_key is null or hash_input is null or hash_input !~ '^[0-9a-f]{64}$'
        or proof_input is distinct from encode(extensions.hmac(
          'receipt:'||actor||':'||chosen||':'||hash_input,signing_key,'sha256'),'hex')
        then raise sqlstate 'PT403'; end if;
      insert into food_diary.receipts(member_id,id,visit_id) values(actor,chosen,v.id);
    end if;
  end if;
  update food_diary.visits set paid_krw=paid,expense_version=expense_version+1 where id=v.id;
  return food_diary.expense_response(v.id);
exception when unique_violation then raise sqlstate 'PT409';
  when invalid_text_representation or numeric_value_out_of_range then raise sqlstate 'PT400';
end $$;
revoke all on function public.food_diary_pilot_edit_expense(uuid,integer,jsonb,text,text) from public,anon;
grant execute on function public.food_diary_pilot_edit_expense(uuid,integer,jsonb,text,text) to authenticated;
commit;

-- Show up to ten existing stores suitable for review testing. No sample data.
select s.name as "식당", m.item->>'name' as "승인 메뉴"
from food_diary.stores s
cross join lateral jsonb_array_elements(public.food_diary_store_detail(s.id)->'menus') m(item)
where s.state='active'
order by s.name,m.item->>'name' limit 10;
