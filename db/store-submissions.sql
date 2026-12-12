begin;
create table if not exists food_diary.store_submissions (
  id uuid primary key default gen_random_uuid(),
  author uuid not null references food_diary.members,
  name text not null, address text not null,
  lat double precision not null check(lat between -90 and 90),
  lng double precision not null check(lng between -180 and 180),
  photo uuid not null unique, digest text not null unique,
  request_key text not null, submitted_at timestamptz not null default now(),
  reviewer uuid references food_diary.members check(reviewer<>author),
  reason text, decided_at timestamptz, store_id uuid references food_diary.stores,
  unique(author,request_key)
);
revoke all on food_diary.store_submissions from public,anon,authenticated;
create unique index if not exists pending_store_name_address on food_diary.store_submissions
  (lower(name),lower(address)) where decided_at is null;

alter table food_diary.stores add column if not exists correction_version bigint not null default 0;
alter table food_diary.store_submissions
  add column if not exists correction_id uuid references food_diary.stores,
  add column if not exists original_name text,
  add column if not exists original_address text,
  add column if not exists original_version bigint;

drop function if exists public.food_diary_submit_store(text,text,double precision,double precision,uuid,text,text,text);
create or replace function public.food_diary_submit_store(name_input text,address_input text,
  lat_input double precision,lng_input double precision,photo_input uuid,hash_input text,proof_input text,key_input text,
  correction_input uuid default null,old_name text default null,old_address text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  s food_diary.store_submissions;
  secret_key text;
  source food_diary.stores;
  n text:=trim(name_input);
  a text:=trim(address_input);
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if coalesce(length(n),0) not between 1 and 120 or coalesce(length(a),0) not between 1 and 240
    or (correction_input is null and (old_name is not null or old_address is not null))
    or (correction_input is not null and (old_name is null or old_address is null or (n,a)=(old_name,old_address)))
    or n||a ~ '[[:cntrl:]]' or photo_input is null or coalesce(hash_input,'') !~ '^[a-f0-9]{64}$'
    or coalesce(length(key_input),0) not between 16 and 128
    or lat_input is null or lng_input is null or abs(lat_input)>90 or abs(lng_input)>180
    then raise sqlstate 'PT400'; end if;
  perform 1 from food_diary.members where id=actor and profile_completed for no key update;
  if not found then raise sqlstate 'PT403'; end if;
  select secret into secret_key from food_diary.photo_signing;
  if secret_key is null or proof_input is distinct from encode(extensions.hmac(
    'store:'||actor||':'||photo_input||':'||hash_input,secret_key,'sha256'),'hex') then raise sqlstate 'PT403'; end if;
  select * into s from food_diary.store_submissions where author=actor and request_key=key_input;
  if found then
    if (s.name,s.address,s.lat,s.lng,s.photo,s.digest,s.correction_id,s.original_name,s.original_address) is distinct from
       (n,a,lat_input,lng_input,photo_input,hash_input,correction_input,old_name,old_address) then raise sqlstate 'PT409'; end if;
  else
    if exists(select from food_diary.sanctions where member_id=actor and kind='restrict'
      and overturned_at is null and expires_at>now()) then raise sqlstate 'PT423'; end if;
    if correction_input is not null then
      select * into source from food_diary.stores where id=correction_input and state='active' for share;
      if not found or (source.name,source.address) is distinct from (old_name,old_address)
        then raise sqlstate 'PT409'; end if;
    end if;
    perform pg_advisory_xact_lock(hashtext(lower(n)),hashtext(lower(a)));
    if exists(select from food_diary.stores where id is distinct from correction_input and lower(trim(name))=lower(n) and lower(trim(address))=lower(a))
      then raise sqlstate 'PT409'; end if;
    insert into food_diary.store_submissions(author,name,address,lat,lng,photo,digest,request_key,
      correction_id,original_name,original_address,original_version)
      values(actor,n,a,lat_input,lng_input,photo_input,hash_input,key_input,
        correction_input,old_name,old_address,source.correction_version) returning * into s;
  end if;
  return jsonb_build_object('id',s.id,'status',case when s.decided_at is null then 'pending'
    when s.store_id is null then 'rejected' else 'accepted' end);
exception when unique_violation then raise sqlstate 'PT409';
end $$;

create or replace function public.food_diary_evidence_owner(photo_input uuid)
returns uuid language sql stable security definer set search_path='' as $$
  select author from food_diary.store_submissions where photo=photo_input and
    (author=food_diary.active_uid() or (decided_at is null and exists(select from food_diary.staff
      where member_id=food_diary.active_uid() and role='moderator')))
$$;

create or replace function public.food_diary_store_requests(admin_input boolean)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  staff_role text;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if admin_input then
    select role into staff_role from food_diary.staff where member_id=actor;
    if staff_role is null or staff_role not in ('moderator','auditor') then raise sqlstate 'PT403'; end if;
  end if;
  return jsonb_build_object('items',coalesce((select jsonb_agg(jsonb_build_object(
    'id',s.id,'name',s.name,'address',s.address,'submittedAt',s.submitted_at,
    'status',case when s.decided_at is null then 'pending' when s.store_id is null then 'rejected' else 'accepted' end,
    'decidedAt',s.decided_at,'reason',s.reason,'storeId',s.store_id)
    || case when s.correction_id is not null then jsonb_build_object('correctionOf',jsonb_build_object(
      'id',s.correction_id,'name',s.original_name,'address',s.original_address)) else '{}'::jsonb end
    || case when admin_input then jsonb_build_object('reviewer',s.reviewer) else '{}'::jsonb end
    || case when staff_role='moderator' and s.decided_at is null then
      jsonb_build_object('lat',s.lat,'lng',s.lng,'evidenceUploadId',s.photo) else '{}'::jsonb end
    order by s.priority,s.sort_time desc,s.id) from (
      select r.*,case when admin_input and decided_at is null then 0 else 1 end priority,
        case when admin_input and decided_at is null then -extract(epoch from submitted_at)
          else extract(epoch from coalesce(decided_at,submitted_at)) end sort_time
      from food_diary.store_submissions r where (admin_input and (decided_at is not null or
        (staff_role='moderator' and author<>actor))) or (not admin_input and author=actor)
      order by priority,sort_time desc,id limit 50
    ) s),'[]'::jsonb));
end $$;

create or replace function public.food_diary_decide_store(submission_input uuid,approve_input boolean,reason_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  s food_diary.store_submissions;
  target uuid;
begin
  if not exists(select from food_diary.staff where member_id=actor and role='moderator')
    then raise sqlstate 'PT403'; end if;
  if approve_input is null or coalesce(length(trim(reason_input)),0) not between 1 and 500 then raise sqlstate 'PT400'; end if;
  select * into s from food_diary.store_submissions where id=submission_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  if s.author=actor then raise sqlstate 'PT403'; end if;
  if s.decided_at is not null then
    if (s.reviewer,s.store_id is not null,s.reason) is distinct from (actor,approve_input,trim(reason_input))
      then raise sqlstate 'PT409'; end if;
    target:=s.store_id;
  else
    if approve_input then
      if s.correction_id is not null then
        perform from food_diary.stores where id=s.correction_id and state='active'
          and (name,address,correction_version)=(s.original_name,s.original_address,s.original_version) for update;
        if not found then raise sqlstate 'PT409'; end if;
      end if;
      perform pg_advisory_xact_lock(hashtext(lower(s.name)),hashtext(lower(s.address)));
      if exists(select from food_diary.stores where id is distinct from s.correction_id and lower(trim(name))=lower(s.name) and lower(trim(address))=lower(s.address))
        then raise sqlstate 'PT409'; end if;
      if s.correction_id is null then
        target:=(food_diary.register_observed_store(s.name,s.address)->>'id')::uuid;
      else
        update food_diary.stores set name=s.name,address=s.address,correction_version=correction_version+1
          where id=s.correction_id returning id into target;
      end if;
    end if;
    update food_diary.store_submissions set store_id=target,reviewer=actor,reason=trim(reason_input),decided_at=now()
      where id=s.id;
  end if;
  return jsonb_build_object('id',s.id,'storeId',target,'status',case when approve_input then 'accepted' else 'rejected' end);
end $$;
revoke all on function public.food_diary_submit_store(text,text,double precision,double precision,uuid,text,text,text,uuid,text,text),
 public.food_diary_evidence_owner(uuid),public.food_diary_store_requests(boolean),public.food_diary_decide_store(uuid,boolean,text) from public,anon;
grant execute on function public.food_diary_submit_store(text,text,double precision,double precision,uuid,text,text,text,uuid,text,text),
 public.food_diary_evidence_owner(uuid),public.food_diary_store_requests(boolean),public.food_diary_decide_store(uuid,boolean,text) to authenticated;
commit;
