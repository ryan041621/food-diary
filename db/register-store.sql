begin;
alter table food_diary.stores add column if not exists state text not null default 'active'
  check(state in ('active','merged','moved','closed'));
alter table food_diary.stores add column if not exists canonical_id uuid references food_diary.stores;
create index if not exists store_aliases on food_diary.stores(canonical_id) where canonical_id is not null;
create or replace function food_diary.store_identity(source uuid)
returns uuid language sql stable set search_path='' as $$
  select coalesce(canonical_id,id) from food_diary.stores where id=source
$$;
revoke all on function food_diary.store_identity(uuid) from public,anon,authenticated;

create or replace function food_diary.register_observed_store(name_input text, address_input text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  store_name text := trim(name_input);
  store_address text := trim(address_input);
  saved food_diary.stores;
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401' using message = 'Login required'; end if;
  if coalesce(length(store_name), 0) not between 1 and 120
    or coalesce(length(store_address), 0) not between 1 and 240 then
    raise sqlstate 'PT400' using message = 'Invalid store';
  end if;
  perform pg_advisory_xact_lock(hashtext(lower(store_name)), hashtext(lower(store_address)));
  select * into saved from food_diary.stores
    where lower(trim(name)) = lower(store_name) and lower(trim(address)) = lower(store_address)
    order by (state='active') desc,id limit 1;
  if saved.canonical_id is not null then
    select * into saved from food_diary.stores where id=saved.canonical_id;
  end if;
  if saved.state='closed' then raise sqlstate 'PT410'; end if;
  if saved.id is null then
    insert into food_diary.stores(name, address, origin)
    values (store_name, store_address, 'user_observed') returning * into saved;
  end if;
  return jsonb_build_object('id', saved.id, 'name', saved.name, 'address', saved.address);
end
$$;
revoke all on function food_diary.register_observed_store(text,text) from public,anon,authenticated;
create or replace function public.food_diary_register_store(name_input text,address_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
  if to_regclass('food_diary.photo_signing') is not null then
    if exists(select from food_diary.photo_signing) then raise sqlstate 'PT403'; end if;
  end if;
  return food_diary.register_observed_store(name_input,address_input);
end $$;
revoke all on function public.food_diary_register_store(text,text) from public, anon;
grant execute on function public.food_diary_register_store(text,text) to authenticated;
commit;
