begin;
create table if not exists food_diary.store_events (
  source_id uuid primary key references food_diary.stores,
  target_id uuid references food_diary.stores,
  actor uuid not null references food_diary.members,
  action text not null check(action in ('merge','move','close')),
  reason text not null check(length(trim(reason)) between 1 and 500),
  request_key text not null,
  decided_at timestamptz not null default now(),
  unique(actor,request_key)
);
revoke all on food_diary.store_events from public,anon,authenticated;

-- AFTER INSERT permits retries of an existing idempotent visit after closure.
create or replace function food_diary.require_active_store()
returns trigger language plpgsql set search_path='' as $$
begin
  perform 1 from food_diary.stores where id=new.store_id and state='active' for share;
  if not found then raise sqlstate 'PT410'; end if;
  return new;
end $$;
revoke all on function food_diary.require_active_store() from public,anon,authenticated;
create or replace trigger active_visit after insert on food_diary.visits
  for each row execute function food_diary.require_active_store();
create or replace trigger active_candidate after insert on food_diary.menu_candidates
  for each row execute function food_diary.require_active_store();

create or replace function public.food_diary_store_action(source_input uuid,action_input text,
  target_input uuid,address_input text,reason_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor_id uuid:=food_diary.active_uid();
  src food_diary.stores;
  dest uuid:=target_input;
  prior food_diary.store_events;
  updated_address text:=trim(address_input);
begin
  perform 1 from food_diary.staff where member_id=actor_id and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if action_input is null or action_input not in ('merge','move','close')
    or coalesce(length(trim(reason_input)),0) not between 1 and 500
    or coalesce(length(key_input),0) not between 16 and 128
    or (action_input='merge')<>(target_input is not null) or target_input=source_input
    or (action_input='move')<>(address_input is not null)
    or (action_input='move' and length(updated_address) not between 1 and 240)
    then raise sqlstate 'PT400'; end if;
  -- Serialize the rare directory updates, including chained moves and merges.
  perform pg_advisory_xact_lock(38652478123::bigint);
  select * into prior from food_diary.store_events where actor=actor_id and request_key=key_input;
  if found then
    if (prior.source_id,prior.action,prior.reason) is distinct from (source_input,action_input,trim(reason_input))
      or (action_input='merge' and prior.target_id<>target_input)
      or (action_input='move' and updated_address<>(select address from food_diary.stores where id=prior.target_id))
      then raise sqlstate 'PT409'; end if;
    return jsonb_build_object('id',source_input,'targetId',prior.target_id,'action',action_input);
  end if;
  select * into src from food_diary.stores where id=source_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  if src.state<>'active' then raise sqlstate 'PT409'; end if;
  if action_input='move' then
    perform pg_advisory_xact_lock(hashtext(lower(trim(src.name))),hashtext(lower(updated_address)));
    if exists(select from food_diary.stores where lower(trim(name))=lower(trim(src.name))
      and lower(trim(address))=lower(updated_address)) then raise sqlstate 'PT409'; end if;
    -- No new coordinates or region are inferred from the old address.
    insert into food_diary.stores(name,address,origin) values(src.name,updated_address,'admin_observed')
      returning id into dest;
  elsif action_input='merge' then
    perform 1 from food_diary.stores where id=dest and state='active' for update;
    if not found then raise sqlstate 'PT409'; end if;
  end if;
  if dest is not null then
    insert into food_diary.menus(store_id,name,specialty)
      select distinct on (lower(trim(m.name))) dest,m.name,m.specialty from food_diary.menus m
      where m.store_id=src.id and not exists(select from food_diary.menus n
        where n.store_id=dest and lower(trim(n.name))=lower(trim(m.name)))
      order by lower(trim(m.name)),m.id;
    update food_diary.stores set canonical_id=dest where canonical_id=src.id;
  end if;
  update food_diary.stores set canonical_id=dest,state=case action_input
    when 'merge' then 'merged' when 'move' then 'moved' else 'closed' end where id=src.id;
  delete from food_diary.store_locations where store_id=src.id;
  insert into food_diary.store_events(source_id,target_id,actor,action,reason,request_key)
    values(src.id,dest,actor_id,action_input,trim(reason_input),key_input);
  return jsonb_build_object('id',src.id,'targetId',dest,'action',action_input);
end $$;

create or replace function public.food_diary_store_history(query_input text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role in ('moderator','auditor'))
    then raise sqlstate 'PT403'; end if;
  if query_input is null or length(query_input)>120 then raise sqlstate 'PT400'; end if;
  return jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(q) order by q."decidedAt" desc,q.id) from (
    select s.id,s.name,s.address,e.action,e.reason,e.decided_at as "decidedAt",a.nickname as reviewer,
      t.name as "targetName",t.address as "targetAddress"
    from food_diary.store_events e join food_diary.stores s on s.id=e.source_id
      join food_diary.members a on a.id=e.actor left join food_diary.stores t on t.id=e.target_id
    where strpos(lower(concat_ws(' ',s.name,s.address,t.name,t.address)),lower(trim(query_input)))>0
    order by e.decided_at desc,s.id limit 50
  ) q),'[]'::jsonb));
end $$;
revoke all on function public.food_diary_store_action(uuid,text,uuid,text,text,text),
  public.food_diary_store_history(text) from public,anon;
grant execute on function public.food_diary_store_action(uuid,text,uuid,text,text,text),
  public.food_diary_store_history(text) to authenticated;
-- Resolve old links without exposing any candidate, contributor or payment fields.
create or replace function public.food_diary_store_detail(store_input uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  with current_store as (
    select id,name,address,public.food_diary_store_menus(id) catalog from food_diary.stores
    where id=food_diary.store_identity(store_input) and state='active'
  )
  select jsonb_build_object('store',jsonb_build_object('id',s.id,'name',s.name,'address',s.address,
      'averageRating',s.catalog->'storeAverage','reviewCount',(select count(*) from food_diary.reviews r
        where food_diary.store_identity(r.store_id)=s.id and r.visibility='public' and r.deleted_at is null and r.hidden_at is null)),
    'menus',coalesce((select jsonb_agg(jsonb_build_object('id',m->'id','name',m->'name','storeId',s.id,
      'priceKrw',m->'prices'->0->'krw','averageRating',m->'average')) from jsonb_array_elements(s.catalog->'menus') m),'[]'::jsonb))
  from current_store s
$$;
revoke all on function public.food_diary_store_detail(uuid) from public;
grant execute on function public.food_diary_store_detail(uuid) to anon,authenticated;
commit;
