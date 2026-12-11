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

-- Decisions are made in the operator SQL session. Keep the reviewer and result
-- together so retrying a decision never creates another menu or audit entry.
create table if not exists food_diary.menu_decisions (
  candidate_id uuid primary key references food_diary.menu_candidates,
  approved boolean not null,
  menu_id uuid references food_diary.menus,
  reviewer text not null,
  reviewed_at timestamptz not null default now(),
  check (approved = (menu_id is not null))
);
alter table food_diary.menu_decisions enable row level security;
revoke all on food_diary.menu_decisions from public, anon, authenticated;

create or replace function food_diary.review_menu_candidate(candidate_input uuid, approve_input boolean)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  candidate food_diary.menu_candidates;
  prior food_diary.menu_decisions;
  menu_result uuid;
begin
  if approve_input is null then raise exception 'Decision required'; end if;
  select * into strict candidate from food_diary.menu_candidates where id = candidate_input for update;
  select * into prior from food_diary.menu_decisions where candidate_id = candidate_input;
  if found then
    if prior.approved <> approve_input then raise exception 'Candidate already reviewed'; end if;
    return prior.menu_id;
  end if;
  if approve_input then
    perform pg_advisory_xact_lock(hashtext(candidate.store_id::text), hashtext(lower(trim(candidate.name))));
    select id into menu_result from food_diary.menus where store_id = candidate.store_id
      and lower(trim(name)) = lower(trim(candidate.name)) order by id limit 1;
    if menu_result is null then
      insert into food_diary.menus(store_id, name) values(candidate.store_id, candidate.name)
        returning id into menu_result;
    end if;
  end if;
  insert into food_diary.menu_decisions(candidate_id, approved, menu_id, reviewer)
    values(candidate.id, approve_input, menu_result, current_user);
  return menu_result;
end
$$;
revoke all on function food_diary.review_menu_candidate(uuid,boolean) from public, anon, authenticated;

create or replace function public.food_diary_store_menus(store_input uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'menus', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name, id)
      from food_diary.menus where store_id = store_input), '[]'::jsonb),
    'submitted', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by created_at desc, id)
      from food_diary.menu_candidates c where store_id = store_input and contributor_id = auth.uid()
        and not exists(select 1 from food_diary.menu_decisions d where d.candidate_id = c.id)), '[]'::jsonb)
    , 'reviewed', coalesce((select jsonb_agg(jsonb_build_object('name', c.name, 'approved', d.approved)
        order by d.reviewed_at desc, c.id)
      from food_diary.menu_candidates c join food_diary.menu_decisions d on d.candidate_id = c.id
      where c.store_id = store_input and c.contributor_id = auth.uid()), '[]'::jsonb)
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
