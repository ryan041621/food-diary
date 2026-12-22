-- Apply once after phase2.sql and photo-pilot.sql. No store location or staff changes.
begin;
do $$ begin
  if to_regprocedure('food_diary.pilot_token()') is null or to_regclass('food_diary.pilot_objects') is null
    then raise exception 'Apply photo-pilot.sql first'; end if;
end $$;

-- Expose availability to the visit owner without returning coordinates.
create or replace function public.food_diary_visit_reviews(visit_input uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('verification',v.verification,'gpsStatus',
    case
      when v.verification<>'general' or exists(select from food_diary.revisit_decisions d where d.visit_id=v.id) then 'closed'
      when v.recorded_date<>(now() at time zone 'Asia/Seoul')::date or v.activity_date<>v.recorded_date then 'not_today'
      when not exists(select from food_diary.store_locations l join food_diary.stores s on s.id=l.store_id
        where l.store_id=v.store_id and s.state='active') then 'no_location'
      else 'ready' end,
    'items',coalesce((
    select jsonb_agg(jsonb_build_object('id',r.id,'menuName',m.name,'stars',r.stars,
      'body',r.body,'visibility',r.visibility,'foodUploadId',r.food_asset_id)
      order by r.created_at desc,r.id)
    from food_diary.reviews r join food_diary.menus m on m.id = r.menu_id
    where r.visit_id = v.id and r.member_id = food_diary.active_uid() and r.deleted_at is null
  ),'[]'::jsonb)) from food_diary.visits v where v.id = visit_input and v.member_id = food_diary.active_uid()
$$;

revoke all on function public.food_diary_visit_reviews(uuid) from public,anon;
grant execute on function public.food_diary_visit_reviews(uuid) to authenticated;

-- Mirror the R2 distance, timing, revisit and XP rules for the private DB pilot.
create or replace function public.food_diary_pilot_verify(visit_input uuid,key_input text,token_input uuid,
  photo_input uuid,
  lat_input double precision,lon_input double precision,accuracy_input double precision)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  v food_diary.visits%rowtype;
  ticket food_diary.captures%rowtype;
  loc food_diary.store_locations%rowtype;
  uploaded timestamptz;
  outcome_value text := 'general';

begin
  perform food_diary.pilot_token();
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
  -- Use the original database upload time. Neither the client nor a retry can override it.
  select created_at into uploaded from food_diary.pilot_objects
    where path='food/'||actor||'/'||photo_input||'.png' and owner_id=actor and kind='food' and photo_id=photo_input;
  if not found then raise sqlstate 'PT404'; end if;
  perform 1 from food_diary.reviews where visit_id=v.id and member_id=actor and food_asset_id=photo_input
    and deleted_at is null and created_at>=ticket.issued_at for share;
  if not found then raise sqlstate 'PT404'; end if;
  perform 1 from food_diary.members where id=actor for no key update;
  select * into loc from food_diary.store_locations where store_id=v.store_id;
  if found and exists(select from food_diary.stores where id=v.store_id and state='active')
    and v.recorded_date=v.activity_date and v.verification='general' and accuracy_input<=50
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
revoke all on function public.food_diary_pilot_verify(uuid,text,uuid,uuid,double precision,double precision,double precision) from public,anon;
grant execute on function public.food_diary_pilot_verify(uuid,text,uuid,uuid,double precision,double precision,double precision) to authenticated;
-- Apply after phase2.sql. Independent of the optional GPS pilot.
create table if not exists food_diary.monthly_budgets(
 member_id uuid references food_diary.members on delete cascade,
 month_key text not null,
 amount integer check(amount between 1 and 999999999),
 version integer not null default 1,
 primary key(member_id,month_key)
);
revoke all on food_diary.monthly_budgets from public,anon,authenticated;
alter table food_diary.monthly_budgets enable row level security;

create or replace function food_diary.clear_budgets() returns trigger language plpgsql security definer set search_path='' as $$
begin
 delete from food_diary.monthly_budgets where member_id=new.member_id;
 return new;
end $$;
revoke all on function food_diary.clear_budgets() from public,anon,authenticated;
create or replace trigger clear_budgets after insert on food_diary.withdrawals
 for each row execute function food_diary.clear_budgets();

create or replace function public.food_diary_set_budget(month_input text,amount_input integer,version_input integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=food_diary.active_uid(); current_version integer; old_amount integer;
begin
 if actor is null then raise sqlstate 'PT401'; end if;
 if month_input is null or month_input !~ '^[1-9][0-9]{3}-(0[1-9]|1[0-2])$' or month_input<'1900-01'
    or month_input>to_char(now() at time zone 'Asia/Seoul','YYYY-MM')
    or version_input is null or version_input not between 0 and 2147483646
    or amount_input not between 1 and 999999999 then raise sqlstate 'PT400'; end if;
 perform from food_diary.members where id=actor for update;
 if food_diary.active_uid() is null then raise sqlstate 'PT401'; end if;
 select version,amount into current_version,old_amount from food_diary.monthly_budgets
 where member_id=actor and month_key=month_input;
 current_version:=coalesce(current_version,0);
 if old_amount is distinct from amount_input then
   if version_input<>current_version then raise sqlstate 'PT409'; end if;
   current_version:=current_version+1;
   -- Keep the revision after clearing a goal so a stale browser cannot restore it.
   insert into food_diary.monthly_budgets(member_id,month_key,amount,version)
   values(actor,month_input,amount_input,current_version)
   on conflict(member_id,month_key) do update set amount=excluded.amount,version=excluded.version;
 end if;
 return jsonb_build_object('amount',amount_input,'version',current_version);
end $$;
revoke all on function public.food_diary_set_budget(text,integer,integer) from public,anon;
grant execute on function public.food_diary_set_budget(text,integer,integer) to authenticated;

create or replace function public.food_diary_calendar(month_input text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  first_day date;
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401' using message = 'Login required'; end if;
  if month_input is null or month_input !~ '^[1-9][0-9]{3}-(0[1-9]|1[0-2])$' then
    raise sqlstate 'PT400' using message = 'Invalid month';
  end if;
  first_day := (month_input || '-01')::date;
  return (
    select jsonb_build_object('budget',coalesce((
      select jsonb_build_object('amount',b.amount,'version',b.version)
      from food_diary.monthly_budgets b where b.member_id=food_diary.active_uid() and b.month_key=month_input
    ),jsonb_build_object('amount',null,'version',0)), 'items', coalesce(jsonb_agg(jsonb_build_object(
      'id', v.id, 'recordedDate', v.recorded_date, 'storeId', s.id,
      'storeName', s.name, 'paidKrw', v.paid_krw,
      'reviews', coalesce((
        select jsonb_agg(jsonb_build_object('menuName',m.name,'stars',r.stars,
          'foodUploadId',r.food_asset_id) order by r.created_at desc,r.id)
        from food_diary.reviews r join food_diary.menus m on m.id = r.menu_id
        where r.visit_id = v.id and r.member_id = v.member_id and r.deleted_at is null
      ), '[]'::jsonb))
      order by v.recorded_date desc, v.created_at desc, v.id desc), '[]'::jsonb))
    from food_diary.visits v join food_diary.stores s on s.id = v.store_id
    where v.member_id = food_diary.active_uid() and v.recorded_date >= first_day
      and v.recorded_date < first_day + interval '1 month'
  );
end
$$;
revoke all on function public.food_diary_calendar(text) from public, anon;
grant execute on function public.food_diary_calendar(text) to authenticated;
-- Requires phase2.sql. Existing saved stores remain in place.
alter table food_diary.saved_stores
 add column if not exists plan text not null default 'saved' check(plan in ('saved','want','again')),
 add column if not exists tags text not null default '' check(length(tags)<=100),
 add column if not exists note text not null default '' check(length(note)<=500),
 add column if not exists revision uuid not null default gen_random_uuid();

create or replace function public.food_diary_favorites(store_input uuid, saved_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=food_diary.active_uid();
begin
 if actor is null then raise sqlstate 'PT401'; end if;
 if (store_input is null)<>(saved_input is null) then raise sqlstate 'PT400'; end if;
 if saved_input then
   perform from food_diary.stores where id=store_input and state='active' for share;
   if not found then raise sqlstate 'PT410'; end if;
   insert into food_diary.saved_stores(member_id,store_id) values(actor,store_input) on conflict do nothing;
 elsif not saved_input then
   -- Older clients must not discard notes on a single star tap.
   perform from food_diary.saved_stores where member_id=actor and store_id=store_input for update;
   if found then
     delete from food_diary.saved_stores where member_id=actor and store_id=store_input
       and plan='saved' and tags='' and note='';
     if not found then raise sqlstate 'PT409'; end if;
   end if;
 end if;
 return (select jsonb_build_object(
    'ids',coalesce(jsonb_agg(f.store_id order by f.added_at,f.store_id),'[]'::jsonb),
    'details',coalesce(jsonb_object_agg(f.store_id,jsonb_build_object(
      'name',s.name,'address',s.address,'active',s.state='active',
      'plan',f.plan,'tags',f.tags,'note',f.note,'revision',f.revision)),'{}'::jsonb))
   from food_diary.saved_stores f join food_diary.stores s on s.id=f.store_id where f.member_id=actor);
end $$;

create or replace function public.food_diary_favorite_details(store_input uuid, revision_input uuid,
 plan_input text, tags_input text, note_input text, remove_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=food_diary.active_uid(); old_row food_diary.saved_stores;
begin
 if actor is null then raise sqlstate 'PT401'; end if;
 if store_input is null or revision_input is null or remove_input is null or
    plan_input is null or plan_input not in ('saved','want','again') or
    tags_input is null or length(tags_input)>100 or note_input is null or length(note_input)>500
 then raise sqlstate 'PT400'; end if;
 select * into old_row from food_diary.saved_stores where member_id=actor and store_id=store_input for update;
 if not found then
   if not remove_input then raise sqlstate 'PT409'; end if;
 elsif remove_input then
   if old_row.revision<>revision_input then raise sqlstate 'PT409'; end if;
   delete from food_diary.saved_stores where member_id=actor and store_id=store_input;
 elsif (old_row.plan,old_row.tags,old_row.note) is distinct from (plan_input,tags_input,note_input) then
   if old_row.revision<>revision_input then raise sqlstate 'PT409'; end if;
   update food_diary.saved_stores set plan=plan_input,tags=tags_input,note=note_input,revision=gen_random_uuid()
     where member_id=actor and store_id=store_input;
 end if;
 return public.food_diary_favorites(null,null);
end $$;
revoke all on function public.food_diary_favorite_details(uuid,uuid,text,text,text,boolean),
 public.food_diary_favorites(uuid,boolean) from public,anon;
grant execute on function public.food_diary_favorite_details(uuid,uuid,text,text,text,boolean),
 public.food_diary_favorites(uuid,boolean) to authenticated;
commit;
