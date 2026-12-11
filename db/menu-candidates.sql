begin;

create table if not exists food_diary.menu_candidates (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references food_diary.stores,
  contributor_id uuid not null,
  name text not null check (length(trim(name)) between 1 and 120),
  created_at timestamptz not null default now()
);
create unique index if not exists menu_candidates_contributor_name
  on food_diary.menu_candidates(store_id, contributor_id, lower(trim(name)));
alter table food_diary.menu_candidates enable row level security;
revoke all on food_diary.menu_candidates from public, anon, authenticated;

create or replace function public.food_diary_store_menus(store_input uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'menus', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name, id)
      from food_diary.menus where store_id = store_input), '[]'::jsonb),
    'submitted', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by created_at desc, id)
      from food_diary.menu_candidates where store_id = store_input and contributor_id = auth.uid()), '[]'::jsonb)
  ) from food_diary.stores where id = store_input
$$;

create or replace function public.food_diary_propose_menu(store_input uuid, name_input text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise sqlstate 'PT401' using message = 'Login required'; end if;
  if coalesce(length(trim(name_input)), 0) not between 1 and 120
     or not exists(select 1 from food_diary.stores where id = store_input) then
    raise sqlstate 'PT400' using message = 'Invalid menu';
  end if;
  if not exists(select 1 from food_diary.menus where store_id = store_input and lower(trim(name)) = lower(trim(name_input))) then
    insert into food_diary.menu_candidates(store_id, contributor_id, name)
      values(store_input, auth.uid(), trim(name_input)) on conflict do nothing;
  end if;
  return public.food_diary_store_menus(store_input);
end
$$;

revoke all on function public.food_diary_store_menus(uuid), public.food_diary_propose_menu(uuid,text) from public, anon;
grant execute on function public.food_diary_store_menus(uuid), public.food_diary_propose_menu(uuid,text) to authenticated;
commit;
