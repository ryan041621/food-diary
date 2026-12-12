begin;
-- Only operator-confirmed coordinates. Never store a member's coordinates.
create table if not exists food_diary.store_locations (
  store_id uuid primary key references food_diary.stores,
  latitude double precision not null check(latitude between -90 and 90),
  longitude double precision not null check(longitude between -180 and 180)
);
create table if not exists food_diary.captures (
  token uuid primary key default gen_random_uuid(),
  member_id uuid not null references food_diary.members,
  visit_id uuid not null references food_diary.visits,
  issue_key text not null,
  issued_at timestamptz not null default now(),
  submit_key text,
  photo_id uuid references food_diary.food_assets,
  outcome text check(outcome in ('general','pending','verified')),
  unique(member_id,issue_key), unique(member_id,submit_key)
);
revoke all on food_diary.captures,food_diary.store_locations from public,anon,authenticated;
create index if not exists recent_captures on food_diary.captures(member_id,issued_at) where outcome='verified';

create table if not exists food_diary.revisit_decisions (
  visit_id uuid primary key references food_diary.visits,
  reviewer uuid not null references food_diary.members,
  accepted boolean not null,
  reason text not null check(length(trim(reason)) between 1 and 500),
  decided_at timestamptz not null default now()
);
revoke all on food_diary.revisit_decisions from public,anon,authenticated;

create or replace function public.food_diary_capture(visit_input uuid,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  ticket food_diary.captures%rowtype;
  today date := (now() at time zone 'Asia/Seoul')::date;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  perform 1 from food_diary.visits where id=visit_input and member_id=actor for update;
  if not found then raise sqlstate 'PT404'; end if;
  select * into ticket from food_diary.captures where member_id=actor and issue_key=key_input;
  if found then
    if ticket.visit_id <> visit_input then raise sqlstate 'PT409'; end if;
  else
    if not exists(select from food_diary.visits v join food_diary.store_locations l on l.store_id=v.store_id
      where v.id=visit_input and v.verification='general' and v.activity_date=today and v.recorded_date=today and not exists(select from food_diary.revisit_decisions d where d.visit_id=v.id))
      then raise sqlstate 'PT409'; end if;
    insert into food_diary.captures(member_id,visit_id,issue_key)
      values(actor,visit_input,key_input) returning * into ticket;
  end if;
  return jsonb_build_object('token',ticket.token,'expiresAt',ticket.issued_at+interval '5 minutes');
exception when unique_violation then raise sqlstate 'PT409';
end $$;

create or replace function public.food_diary_verify(visit_input uuid,key_input text,token_input uuid,
  photo_input uuid,uploaded_input bigint,signature_input text,
  lat_input double precision,lon_input double precision,accuracy_input double precision)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  v food_diary.visits%rowtype;
  ticket food_diary.captures%rowtype;
  loc food_diary.store_locations%rowtype;
  uploaded timestamptz := to_timestamp(uploaded_input/1000.0);
  outcome_value text := 'general';
  secret_key text;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if key_input is null or length(key_input) not between 16 and 128 or
    lat_input is null or lat_input not between -90 and 90 or lon_input is null or lon_input not between -180 and 180
    or accuracy_input is null or accuracy_input < 0 then raise sqlstate 'PT400'; end if;
  select * into v from food_diary.visits where id=visit_input and member_id=actor for update;
  if not found then raise sqlstate 'PT404'; end if;
  select * into ticket from food_diary.captures where token=token_input and member_id=actor and visit_id=v.id for update;
  if not found then raise sqlstate 'PT404'; end if;
  if ticket.submit_key is not null then
    if key_input<>ticket.submit_key or photo_input is distinct from ticket.photo_id then raise sqlstate 'PT409'; end if;
    return public.food_diary_visit(v.id)-'storeName';
  end if;
  select secret into secret_key from food_diary.photo_signing;
  if secret_key is null or signature_input is null or signature_input is distinct from encode(extensions.hmac(
    'capture:'||actor||':'||photo_input||':'||uploaded_input,secret_key,'sha256'),'hex') then raise sqlstate 'PT403'; end if;
  perform 1 from food_diary.reviews where visit_id=v.id and member_id=actor and food_asset_id=photo_input
    and deleted_at is null and created_at>=ticket.issued_at for share;
  if not found then raise sqlstate 'PT404'; end if;
  perform 1 from food_diary.members where id=actor for no key update;
  select * into loc from food_diary.store_locations where store_id=v.store_id;
  if found and v.verification='general' and accuracy_input<=50
    and not exists(select from food_diary.revisit_decisions where visit_id=v.id)
    and uploaded between ticket.issued_at and ticket.issued_at+interval '5 minutes'
    and now() between uploaded-interval '5 seconds' and uploaded+interval '24 hours'
    and (uploaded at time zone 'Asia/Seoul')::date=v.activity_date
    and not exists(select from food_diary.sanctions where visit_id=v.id and kind='revoke_xp' and overturned_at is null)
    and sin(radians(lat_input-loc.latitude)/2)^2 +
        cos(radians(lat_input))*cos(radians(loc.latitude))*sin(radians(lon_input-loc.longitude)/2)^2
          <= sin(100.0/(2*6371000))^2 then
    if exists(select from food_diary.captures c join food_diary.visits prev on prev.id=c.visit_id
      where c.member_id=actor and c.outcome='verified' and food_diary.store_identity(prev.store_id)=food_diary.store_identity(v.store_id)
      and abs(extract(epoch from c.issued_at-ticket.issued_at))<7200) then
      outcome_value := 'pending';
    else
      outcome_value := 'verified';
    end if;
    update food_diary.visits set verification=outcome_value where id=v.id;
    if outcome_value='verified' then
      perform food_diary.award_visit_xp(v.id,actor);
      insert into food_diary.record_mission_credits(member_id,mission,period_start,rule_version,xp)
        values(actor,'daily_verify',v.activity_date,1,10) on conflict do nothing;
    end if;
  end if;
  update food_diary.captures set submit_key=key_input,photo_id=photo_input,outcome=outcome_value where token=ticket.token;
  return public.food_diary_visit(v.id)-'storeName';
exception when unique_violation then raise sqlstate 'PT409';
end $$;
revoke all on function public.food_diary_capture(uuid,text),
 public.food_diary_verify(uuid,text,uuid,uuid,bigint,text,double precision,double precision,double precision) from public,anon;
grant execute on function public.food_diary_capture(uuid,text),
 public.food_diary_verify(uuid,text,uuid,uuid,bigint,text,double precision,double precision,double precision) to authenticated;

create or replace function public.food_diary_decide_revisit(visit_input uuid,approve_input boolean,reason_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  v food_diary.visits%rowtype;
  decision text := case when approve_input then 'verified' else 'general' end;
begin
  perform 1 from food_diary.staff where member_id=actor and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if approve_input is null or reason_input is null or length(trim(reason_input)) not between 1 and 500
    then raise sqlstate 'PT400'; end if;
  select * into v from food_diary.visits where id=visit_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  if actor=v.member_id then raise sqlstate 'PT403'; end if;
  if exists(select from food_diary.revisit_decisions where visit_id=v.id and reviewer=actor
    and accepted=approve_input and reason=trim(reason_input)) then
    return jsonb_build_object('verification',decision);
  end if;
  if v.verification<>'pending' or exists(select from food_diary.revisit_decisions where visit_id=v.id)
    then raise sqlstate 'PT409'; end if;
  if approve_input then
    perform 1 from food_diary.captures c join food_diary.reviews r on r.food_asset_id=c.photo_id
      where c.visit_id=v.id and c.outcome='pending' and r.deleted_at is null and r.hidden_at is null for share of r;
    if not found or exists(select from food_diary.sanctions where visit_id=v.id and kind='revoke_xp'
      and overturned_at is null) then raise sqlstate 'PT409'; end if;
  end if;
  insert into food_diary.revisit_decisions(visit_id,reviewer,accepted,reason)
    values(v.id,actor,approve_input,trim(reason_input));
  update food_diary.visits set verification=decision where id=v.id;
  if approve_input then
    update food_diary.captures set outcome='verified' where visit_id=v.id and outcome='pending';
    perform food_diary.award_visit_xp(v.id,v.member_id);
    insert into food_diary.record_mission_credits(member_id,mission,period_start,rule_version,xp)
      values(v.member_id,'daily_verify',v.activity_date,1,10) on conflict do nothing;
  end if;
  return jsonb_build_object('verification',decision);
end $$;
revoke all on function public.food_diary_decide_revisit(uuid,boolean,text) from public,anon;
grant execute on function public.food_diary_decide_revisit(uuid,boolean,text) to authenticated;
commit;
