begin;
alter table food_diary.reviews add column if not exists hidden_at timestamptz;

create table if not exists food_diary.menu_candidates (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references food_diary.stores,
  contributor_id uuid not null,
  name text not null check (length(trim(name)) between 1 and 120),
  created_at timestamptz not null default now()
);
alter table food_diary.menu_candidates add column if not exists price_krw integer check (price_krw >= 0);
alter table food_diary.menu_candidates add column if not exists request_key text;
create unique index if not exists menu_candidate_request on food_diary.menu_candidates(contributor_id, request_key);
create unique index if not exists menu_candidates_unpriced_name
  on food_diary.menu_candidates(store_id, contributor_id, lower(trim(name))) where price_krw is null;
drop index if exists food_diary.menu_candidates_contributor_name;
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
alter table food_diary.menu_decisions add column if not exists change_kind text check(change_kind in ('menu','price'));
alter table food_diary.menu_decisions enable row level security;
revoke all on food_diary.menu_decisions from public, anon, authenticated;

create or replace function food_diary.review_menu_candidate(candidate_input uuid, approve_input boolean)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  candidate food_diary.menu_candidates;
  prior food_diary.menu_decisions;
  menu_result uuid;
  kind text;
begin
  if approve_input is null then raise exception 'Decision required'; end if;
  select * into strict candidate from food_diary.menu_candidates where id = candidate_input for update;
  select * into prior from food_diary.menu_decisions where candidate_id = candidate_input;
  if found then
    if prior.approved <> approve_input then raise exception 'Candidate already reviewed'; end if;
    return prior.menu_id;
  end if;
  if approve_input then
    perform 1 from food_diary.stores where id=candidate.store_id and state='active' for share;
    if not found then raise sqlstate 'PT410'; end if;
    perform pg_advisory_xact_lock(hashtext(candidate.store_id::text), hashtext(lower(trim(candidate.name))));
    select id into menu_result from food_diary.menus where store_id = candidate.store_id
      and lower(trim(name)) = lower(trim(candidate.name)) order by id limit 1;
    if menu_result is null then
      kind:='menu';
      insert into food_diary.menus(store_id, name) values(candidate.store_id, candidate.name)
        returning id into menu_result;
    elsif candidate.price_krw is not null and candidate.price_krw is distinct from (
      select c.price_krw from food_diary.menu_decisions d
      join food_diary.menu_candidates c on c.id=d.candidate_id
      where d.menu_id in (select historical_id from food_diary.equivalent_menus where current_id=menu_result)
        and d.approved and c.price_krw is not null
      order by d.reviewed_at desc,d.candidate_id desc limit 1
    ) then
      kind:='price';
    end if;
  end if;
  insert into food_diary.menu_decisions(candidate_id, approved, menu_id, reviewer, reviewed_at, change_kind)
    values(candidate.id, approve_input, menu_result, current_user, clock_timestamp(), kind);
  return menu_result;
end
$$;
revoke all on function food_diary.review_menu_candidate(uuid,boolean) from public, anon, authenticated;

create table if not exists food_diary.menu_votes (
  candidate_id uuid not null references food_diary.menu_candidates,
  voter_id uuid not null,
  agrees boolean not null,
  voted_at timestamptz not null default now(),
  primary key(candidate_id, voter_id)
);
alter table food_diary.menu_votes enable row level security;
revoke all on food_diary.menu_votes from public, anon, authenticated;

create index if not exists public_review_ratings on food_diary.reviews(store_id,menu_id,stars)
  where visibility = 'public' and deleted_at is null;

-- Old menu IDs stay valid for historical visits. Active menus also collect
-- ratings and price decisions for equivalent names at their retired aliases.
create or replace view food_diary.equivalent_menus as
  select m.id current_id,old.id historical_id
  from food_diary.menus m join food_diary.stores a on a.canonical_id=m.store_id
  join food_diary.menus old on old.store_id=a.id and lower(trim(old.name))=lower(trim(m.name))
  union all select id,id from food_diary.menus;
revoke all on food_diary.equivalent_menus from public,anon,authenticated;

create or replace function public.food_diary_store_menus(store_input uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'priceProposalsEnabled', true,
    'address',address,'state',state,
    'storeAverage', (select round(avg(r.stars),1) from food_diary.reviews r
      where food_diary.store_identity(r.store_id) = food_diary.store_identity(store_input) and r.visibility = 'public' and r.deleted_at is null and r.hidden_at is null),
    'toVerify', coalesce((select jsonb_agg(to_jsonb(pending) order by pending.id) from (
      select c.id, c.name, c.price_krw as "priceKrw"
      from food_diary.menu_candidates c
      where c.store_id = store_input and c.contributor_id <> food_diary.active_uid()
        and not exists(select 1 from food_diary.menu_decisions d where d.candidate_id = c.id)
        and not exists(select 1 from food_diary.menu_votes v where v.candidate_id = c.id and v.voter_id = food_diary.active_uid())
      order by c.created_at, c.id limit 20
    ) pending), '[]'::jsonb),
    'menus', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name,
        'average', (select round(avg(r.stars),1) from food_diary.reviews r
          where r.menu_id in (select historical_id from food_diary.equivalent_menus where current_id=m.id) and r.visibility = 'public' and r.deleted_at is null and r.hidden_at is null),
        'prices',
        coalesce((select jsonb_agg(jsonb_build_object('krw', c.price_krw, 'approvedAt', d.reviewed_at)
          order by d.reviewed_at desc, d.candidate_id)
          from food_diary.menu_decisions d join food_diary.menu_candidates c on c.id = d.candidate_id
          where d.menu_id in (select historical_id from food_diary.equivalent_menus where current_id=m.id) and d.approved and c.price_krw is not null), '[]'::jsonb))
        order by m.name, m.id)
      from food_diary.menus m where store_id = store_input), '[]'::jsonb),
    'submitted', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'priceKrw', price_krw) order by created_at desc, id)
      from food_diary.menu_candidates c where store_id = store_input and contributor_id = food_diary.active_uid()
        and not exists(select 1 from food_diary.menu_decisions d where d.candidate_id = c.id)), '[]'::jsonb)
    , 'reviewed', coalesce((select jsonb_agg(jsonb_build_object('name', c.name, 'approved', d.approved, 'priceKrw', c.price_krw)
        order by d.reviewed_at desc, c.id)
      from food_diary.menu_candidates c join food_diary.menu_decisions d on d.candidate_id = c.id
      where c.store_id = store_input and c.contributor_id = food_diary.active_uid()), '[]'::jsonb)
  ) from food_diary.stores where id = store_input
$$;

create or replace function public.food_diary_propose_menu(store_input uuid, name_input text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401' using message = 'Login required'; end if;
  if coalesce(length(trim(name_input)), 0) not between 1 and 120
     or not exists(select 1 from food_diary.stores where id = store_input) then
    raise sqlstate 'PT400' using message = 'Invalid menu';
  end if;
  if not exists(select 1 from food_diary.menus where store_id = store_input and lower(trim(name)) = lower(trim(name_input))) then
    insert into food_diary.menu_candidates(store_id, contributor_id, name)
      values(store_input, food_diary.active_uid(), trim(name_input)) on conflict do nothing;
  end if;
  return public.food_diary_store_menus(store_input);
end
$$;

create or replace function public.food_diary_propose_menu_price(
  store_input uuid, name_input text, price_input integer, key_input text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  prior food_diary.menu_candidates;
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401' using message = 'Login required'; end if;
  if coalesce(length(trim(name_input)),0) not between 1 and 120 or price_input is null or price_input < 0
    or coalesce(length(key_input),0) not between 16 and 128
    or not exists(select 1 from food_diary.stores where id = store_input) then
    raise sqlstate 'PT400' using message = 'Invalid price proposal';
  end if;
  perform pg_advisory_xact_lock(hashtext(food_diary.active_uid()::text), hashtext(key_input));
  select * into prior from food_diary.menu_candidates where contributor_id = food_diary.active_uid() and request_key = key_input;
  if found then
    if (prior.store_id, prior.name, prior.price_krw) is distinct from (store_input, trim(name_input), price_input) then
      raise sqlstate 'PT409' using message = 'Idempotency conflict';
    end if;
  else
    perform pg_advisory_xact_lock(hashtext(store_input::text), hashtext(lower(trim(name_input))));
    if not exists(select 1 from food_diary.menu_candidates c where c.store_id = store_input
      and c.contributor_id = food_diary.active_uid() and lower(trim(c.name)) = lower(trim(name_input)) and c.price_krw = price_input
      and not exists(select 1 from food_diary.menu_decisions d where d.candidate_id = c.id)) then
      insert into food_diary.menu_candidates(store_id, contributor_id, name, price_krw, request_key)
        values(store_input, food_diary.active_uid(), trim(name_input), price_input, key_input);
    end if;
  end if;
  return public.food_diary_store_menus(store_input);
end
$$;
revoke all on function public.food_diary_propose_menu_price(uuid,text,integer,text) from public, anon;
grant execute on function public.food_diary_propose_menu_price(uuid,text,integer,text) to authenticated;

revoke all on function public.food_diary_store_menus(uuid), public.food_diary_propose_menu(uuid,text) from public, anon;
grant execute on function public.food_diary_store_menus(uuid), public.food_diary_propose_menu(uuid,text) to authenticated;
create or replace function public.food_diary_vote_menu(store_input uuid, candidate_input uuid, agrees_input boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  author uuid;
  previous_vote boolean;
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401' using message = 'Login required'; end if;
  select contributor_id into author from food_diary.menu_candidates
    where id = candidate_input and store_id = store_input for update;
  if not found or agrees_input is null then raise sqlstate 'PT400' using message = 'Invalid vote'; end if;
  if author = food_diary.active_uid() then raise sqlstate 'PT403' using message = 'Self vote'; end if;
  select agrees into previous_vote from food_diary.menu_votes
    where candidate_id = candidate_input and voter_id = food_diary.active_uid();
  if found then
    if previous_vote <> agrees_input then raise sqlstate 'PT409' using message = 'Already voted'; end if;
  elsif exists(select 1 from food_diary.menu_decisions where candidate_id = candidate_input) then
    raise sqlstate 'PT409' using message = 'Review closed';
  else
    insert into food_diary.menu_votes(candidate_id, voter_id, agrees)
      values(candidate_input, food_diary.active_uid(), agrees_input);
  end if;
  return public.food_diary_store_menus(store_input);
end
$$;
revoke all on function public.food_diary_vote_menu(uuid,uuid,boolean) from public, anon;
grant execute on function public.food_diary_vote_menu(uuid,uuid,boolean) to authenticated;

create or replace function public.food_diary_search_stores(query_input text)
returns jsonb language sql stable security definer set search_path = '' as $$
  with query as (select lower(trim(query_input)) as term),
  matches as (
    select s.id, s.name, s.address, matched.menu, matched.price
    from food_diary.stores s cross join query q
    left join lateral (
      select m.name as menu, latest.price
      from food_diary.menus m
      left join lateral (
        select c.price_krw as price from food_diary.menu_decisions d
        join food_diary.menu_candidates c on c.id = d.candidate_id
        where d.approved and d.menu_id in (select historical_id from food_diary.equivalent_menus where current_id=m.id) and c.price_krw is not null
        order by d.reviewed_at desc, d.candidate_id limit 1
      ) latest on true
      where m.store_id = s.id and q.term <> '' and (
        strpos(lower(m.name), q.term) > 0 or latest.price::text = regexp_replace(q.term, '[,원 ]', '', 'g'))
      order by m.name, m.id limit 1
    ) matched on true
    where s.state='active' and (strpos(lower(s.name), q.term) > 0 or strpos(lower(s.address), q.term) > 0
      or matched.menu is not null or exists(select from food_diary.stores a where a.canonical_id=s.id
        and (strpos(lower(a.name),q.term)>0 or strpos(lower(a.address),q.term)>0)))
    order by s.name, s.address, s.id limit 20
  )
  select jsonb_build_object('stores', coalesce(jsonb_agg(jsonb_strip_nulls(to_jsonb(matches))
    order by name, address, id), '[]'::jsonb)) from matches
$$;
revoke all on function public.food_diary_search_stores(text) from public, anon;
grant execute on function public.food_diary_search_stores(text) to authenticated;
commit;
