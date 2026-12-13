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
commit;
