begin;

create or replace function public.food_diary_register_store(name_input text, address_input text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  store_name text := trim(name_input);
  store_address text := trim(address_input);
  saved food_diary.stores;
begin
  if auth.uid() is null then raise sqlstate 'PT401' using message = 'Login required'; end if;
  if coalesce(length(store_name), 0) not between 1 and 120
    or coalesce(length(store_address), 0) not between 1 and 240 then
    raise sqlstate 'PT400' using message = 'Invalid store';
  end if;
  perform pg_advisory_xact_lock(hashtext(lower(store_name)), hashtext(lower(store_address)));
  select * into saved from food_diary.stores
    where lower(trim(name)) = lower(store_name) and lower(trim(address)) = lower(store_address)
    order by id limit 1;
  if saved.id is null then
    insert into food_diary.stores(name, address, origin)
    values (store_name, store_address, 'user_observed') returning * into saved;
  end if;
  return jsonb_build_object('id', saved.id, 'name', saved.name, 'address', saved.address);
end
$$;
revoke all on function public.food_diary_register_store(text,text) from public, anon;
grant execute on function public.food_diary_register_store(text,text) to authenticated;
commit;
