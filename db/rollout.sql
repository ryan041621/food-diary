begin;
-- supabase-visits
-- Keep a denial marker while Supabase sessions and external deletion jobs expire.
create table if not exists food_diary.withdrawals (
  member_id uuid primary key,
  requested_at timestamptz not null default now(),
  auth_removed_at timestamptz,
  media_removed_at timestamptz
);
revoke all on food_diary.withdrawals from public,anon,authenticated;
create or replace function food_diary.active_uid()
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
  if actor is null then return null; end if;
  perform pg_advisory_xact_lock_shared(58341,hashtext(actor::text));
  if exists(select from food_diary.withdrawals where member_id=actor)
    then raise sqlstate 'PT401'; end if;
  return actor;
end $$;
revoke all on function food_diary.active_uid() from public,anon,authenticated;

alter table food_diary.visits add column if not exists request_key text;
alter table food_diary.visits add column if not exists created_at timestamptz default now();
create unique index if not exists visits_member_request_key on food_diary.visits(member_id, request_key);

create or replace function public.food_diary_search_stores(query_input text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('stores', coalesce(jsonb_agg(to_jsonb(s) order by name, address, id), '[]'::jsonb))
  from (
    select id, name, address from food_diary.stores
    where strpos(lower(name), lower(trim(query_input))) > 0
       or strpos(lower(address), lower(trim(query_input))) > 0
    order by name, address, id limit 20
  ) s
$$;
revoke all on function public.food_diary_search_stores(text) from public, anon;
grant execute on function public.food_diary_search_stores(text) to authenticated;

create or replace function public.food_diary_visit(
  visit_id uuid
) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', v.id, 'storeId', store_id, 'storeName', s.name, 'recordedDate', recorded_date,
    'paidKrw', paid_krw, 'verification', verification)
  from food_diary.visits v join food_diary.stores s on s.id = v.store_id where v.id = visit_id and member_id = food_diary.active_uid()
$$;

create or replace function public.food_diary_recent_visits()
returns jsonb language sql stable security definer set search_path = '' as $$
  with period as (
    select date_trunc('month', now() at time zone 'Asia/Seoul')::date as start_date
  )
  select jsonb_build_object('monthSummary', (
    select jsonb_build_object('month', to_char(p.start_date, 'YYYY-MM'),
      'paidKrw', coalesce(sum(v.paid_krw), 0), 'visitCount', count(v.id),
      'withAmount', count(v.paid_krw))
    from period p left join food_diary.visits v on v.member_id = food_diary.active_uid()
      and v.recorded_date >= p.start_date and v.recorded_date < p.start_date + interval '1 month'
    group by p.start_date
  ), 'previousMonths', (
    select coalesce(jsonb_agg(to_jsonb(m) order by m.month desc), '[]'::jsonb)
    from (
      select to_char(v.recorded_date, 'YYYY-MM') as month,
        coalesce(sum(v.paid_krw), 0) as "paidKrw", count(*) as "visitCount",
        count(v.paid_krw) as "withAmount"
      from food_diary.visits v cross join period p
      where v.member_id = food_diary.active_uid() and v.recorded_date < p.start_date
      group by to_char(v.recorded_date, 'YYYY-MM')
    ) m
  ), 'items', coalesce(jsonb_agg(
    jsonb_build_object('id', id, 'storeName', name, 'recordedDate', recorded_date, 'paidKrw', paid_krw)
    order by recorded_date desc, created_at desc, id desc), '[]'::jsonb))
  from (
    select v.id, s.name, recorded_date, paid_krw, created_at from food_diary.visits v
    join food_diary.stores s on s.id = v.store_id
    where member_id = food_diary.active_uid()
    order by recorded_date desc, created_at desc, v.id desc limit 20
  ) recent
$$;
revoke all on function public.food_diary_recent_visits() from public, anon;
grant execute on function public.food_diary_recent_visits() to authenticated;

create or replace function public.food_diary_create_visit(
  store_id_input uuid, recorded_date_input date, paid_krw_input integer, request_key_input text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := food_diary.active_uid();
  saved food_diary.visits;
begin
  if actor is null then raise sqlstate 'PT401' using message = 'Login required'; end if;
  if request_key_input is null or length(request_key_input) not between 16 and 128
    or recorded_date_input is null or not isfinite(recorded_date_input) or paid_krw_input < 0
    or not exists (select 1 from food_diary.stores where id = store_id_input) then
    raise sqlstate 'PT400' using message = 'Invalid visit';
  end if;
  insert into food_diary.members(id, nickname) values (actor, '회원') on conflict (id) do nothing;
  insert into food_diary.visits(member_id, store_id, recorded_date, activity_date, paid_krw, request_key)
    values (actor, store_id_input, recorded_date_input, (now() at time zone 'Asia/Seoul')::date, paid_krw_input, request_key_input)
    on conflict (member_id, request_key) do nothing returning * into saved;
  if saved.id is null then
    select * into strict saved from food_diary.visits where member_id = actor and request_key = request_key_input;
    if (saved.store_id, saved.recorded_date, saved.paid_krw) is distinct from
       (store_id_input, recorded_date_input, paid_krw_input) then
      raise sqlstate 'PT409' using message = 'Idempotency conflict';
    end if;
  end if;
  return public.food_diary_visit(saved.id);
end
$$;
revoke all on function public.food_diary_visit(uuid), public.food_diary_create_visit(uuid,date,integer,text) from public, anon;
grant execute on function public.food_diary_visit(uuid), public.food_diary_create_visit(uuid,date,integer,text) to authenticated;
-- register-store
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
-- menu-candidates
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
-- visit-calendar
create index if not exists visits_member_date on food_diary.visits(member_id, recorded_date);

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
    select jsonb_build_object('items', coalesce(jsonb_agg(jsonb_build_object(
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
-- profile
alter table food_diary.members
  add column if not exists profile_completed boolean not null default false,
  add column if not exists favorite_food text check (length(favorite_food) between 1 and 80),
  add column if not exists activity_region text check (length(activity_region) between 1 and 80),
  add column if not exists region_id uuid;

-- Only a database operator assigns roles. No default accounts.
create table if not exists food_diary.staff (
  member_id uuid primary key references food_diary.members,
  role text not null check(role in ('auditor','moderator'))
);
revoke all on food_diary.staff from public,anon,authenticated;

create or replace function public.food_diary_profile()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  actor uuid := food_diary.active_uid();
  profile jsonb;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  select jsonb_strip_nulls(jsonb_build_object('id',id,'nickname',nickname,'favoriteFood',favorite_food,
    'activityRegion',activity_region,'regionId',region_id,
    'moderationRole',(select role from food_diary.staff where member_id=actor)))
    into profile from food_diary.members where id=actor and profile_completed;
  return coalesce(profile,jsonb_build_object('needsNickname',true));
end
$$;

create or replace function public.food_diary_put_profile(
  nickname_input text, favorite_input text, region_input text, region_id_input uuid
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := food_diary.active_uid();
  chosen text := trim(nickname_input);
  food text := nullif(trim(favorite_input),'');
  region text := nullif(trim(region_input),'');
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if chosen is null or length(chosen) not between 1 and 30 or chosen !~ '[^[:space:]]'
    or length(food)>80 or length(region)>80
    or concat(chosen,food,region) ~ '[[:cntrl:]]' then raise sqlstate 'PT400'; end if;
  insert into food_diary.members(id,nickname,profile_completed,favorite_food,activity_region,region_id)
    values(actor,chosen,true,food,region,region_id_input)
    on conflict(id) do update set nickname=excluded.nickname,profile_completed=true,
      favorite_food=excluded.favorite_food,activity_region=excluded.activity_region,region_id=excluded.region_id;
  return public.food_diary_profile();
end
$$;
revoke all on function public.food_diary_profile(),public.food_diary_put_profile(text,text,text,uuid)
  from public,anon;
grant execute on function public.food_diary_profile(),public.food_diary_put_profile(text,text,text,uuid)
  to authenticated;
-- visit-reviews
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

alter table food_diary.food_assets add column if not exists pattern_v1 bit(64);
create index if not exists member_pattern_candidates on food_diary.food_assets(member_id)
  where pattern_v1 is not null;
-- Provision separately. No key is shipped in the migration or returned by RPC.
create table if not exists food_diary.photo_signing (
  singleton boolean primary key default true check (singleton),
  secret text not null check (secret ~ '^[0-9a-f]{64}$')
);
revoke all on food_diary.photo_signing from public, anon, authenticated;

create table if not exists food_diary.review_requests (
  member_id uuid not null references food_diary.members,
  request_key text not null,
  payload jsonb not null,
  result jsonb not null,
  primary key (member_id, request_key)
);

create or replace function public.food_diary_save_review(
  visit_input uuid, menu_input uuid, photo_input uuid, hash_input text, proof_input text,
  stars_input numeric, body_input text, visibility_input text, key_input text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  owner_id uuid := food_diary.active_uid();
  store uuid;
  signing_key text;
  pattern text;
  signature text:=proof_input;
  previous food_diary.review_requests%rowtype;
  payload_json jsonb;
  result_json jsonb;
  review_id uuid;
begin
  if owner_id is null then raise sqlstate 'PT401'; end if;
  if photo_input is null or hash_input is null or hash_input !~ '^[0-9a-f]{64}$'
    or stars_input is null or stars_input not between 1 and 5 or stars_input <> trunc(stars_input)
    or length(body_input) > 1000 or visibility_input is null or visibility_input not in ('private','public')
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  select secret into signing_key from food_diary.photo_signing;
  if signing_key is null then raise sqlstate 'PT503'; end if;
  if proof_input ~ '^[01]{64}:[a-f0-9]{64}$' then
    pattern:=split_part(proof_input,':',1);
    signature:=split_part(proof_input,':',2);
  end if;
  if signature is distinct from encode(extensions.hmac(
      owner_id::text || ':' || photo_input::text || ':' || hash_input || coalesce(':'||pattern,''), signing_key, 'sha256'), 'hex')
    then raise sqlstate 'PT403'; end if;
  select store_id into store from food_diary.visits where id = visit_input and member_id = owner_id for update;
  if not found then raise sqlstate 'PT404'; end if;
  payload_json := jsonb_build_array(visit_input,menu_input,photo_input,hash_input,stars_input,body_input,visibility_input);
  select * into previous from food_diary.review_requests where member_id = owner_id and request_key = key_input;
  if found then
    if previous.payload <> payload_json then raise sqlstate 'PT409'; end if;
    return previous.result;
  end if;
  if not exists(select from food_diary.menus where id = menu_input and store_id = store)
    then raise sqlstate 'PT400'; end if;
  -- Visits created by older clients used the diary date even for general visits.
  -- Preserve all issued slots and verified activity dates.
  update food_diary.visits v set activity_date = (v.created_at at time zone 'Asia/Seoul')::date
    where v.id = visit_input and v.verification = 'general' and v.created_at is not null
      and v.activity_date <> (v.created_at at time zone 'Asia/Seoul')::date
      and not exists(select from food_diary.visit_xp_slots s where s.visit_id=v.id);
  insert into food_diary.food_assets(id,member_id,storage_key,sha256,pattern_v1)
    values(photo_input,owner_id,'food/' || owner_id || '/' || photo_input || '.png',hash_input,pattern::bit(64));
  insert into food_diary.reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,body,visibility)
    values(owner_id,store,visit_input,menu_input,photo_input,stars_input,body_input,visibility_input)
    returning id into review_id;
  select jsonb_build_object('id',review_id,'xpGranted',granted,'xpStatus',status) into result_json
    from food_diary.award_visit_xp(visit_input,owner_id);
  result_json := result_json || jsonb_build_object('missionXp',food_diary.credit_record_missions(owner_id,(now() at time zone 'Asia/Seoul')::date));
  insert into food_diary.review_requests values(owner_id,key_input,payload_json,result_json);
  return result_json;
exception when unique_violation then raise sqlstate 'PT409';
end
$$;

create or replace function public.food_diary_visit_reviews(visit_input uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('items',coalesce((
    select jsonb_agg(jsonb_build_object('id',r.id,'menuName',m.name,'stars',r.stars,
      'body',r.body,'visibility',r.visibility,'foodUploadId',r.food_asset_id)
      order by r.created_at desc,r.id)
    from food_diary.reviews r join food_diary.menus m on m.id = r.menu_id
    where r.visit_id = v.id and r.member_id = food_diary.active_uid() and r.deleted_at is null
  ),'[]'::jsonb)) from food_diary.visits v where v.id = visit_input and v.member_id = food_diary.active_uid()
$$;

create or replace function public.food_diary_change_review(review_input uuid, action_input text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if action_input is null or action_input not in ('private','public','delete') then raise sqlstate 'PT400'; end if;
  update food_diary.reviews set
    visibility = case when action_input = 'delete' then 'private' else action_input end,
    deleted_at = case when action_input = 'delete' then now() end
    where member_id = food_diary.active_uid() and id = review_input and deleted_at is null;
  if not found then raise sqlstate 'PT404'; end if;
  return jsonb_build_object('id',review_input);
end
$$;
revoke all on function public.food_diary_save_review(uuid,uuid,uuid,text,text,numeric,text,text,text),
  public.food_diary_visit_reviews(uuid),public.food_diary_change_review(uuid,text) from public,anon;
grant execute on function public.food_diary_save_review(uuid,uuid,uuid,text,text,numeric,text,text,text),
  public.food_diary_visit_reviews(uuid),public.food_diary_change_review(uuid,text) to authenticated;
-- Only the author's live reviews authorize the private photo route.
create or replace function public.food_diary_photo_owner(photo_input uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select member_id from food_diary.reviews
  where member_id = food_diary.active_uid() and food_asset_id = photo_input and deleted_at is null
$$;
revoke all on function public.food_diary_photo_owner(uuid) from public, anon;
grant execute on function public.food_diary_photo_owner(uuid) to authenticated;
-- public-feed
alter table food_diary.reviews add column if not exists hidden_at timestamptz;
alter table food_diary.stores add column if not exists region_id uuid;
create index if not exists review_feed_order on food_diary.reviews(created_at desc,id desc)
  where deleted_at is null and hidden_at is null and visibility='public';

create table if not exists food_diary.follows (
  follower uuid not null references food_diary.members,
  followed uuid not null references food_diary.members,
  primary key(follower,followed), check(follower<>followed)
);
create table if not exists food_diary.likes (
  review_id uuid not null references food_diary.reviews,
  member_id uuid not null references food_diary.members,
  primary key(review_id,member_id)
);
create table if not exists food_diary.comments (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity unique,
  member_id uuid not null references food_diary.members,
  review_id uuid not null references food_diary.reviews,
  body text not null check(length(trim(body)) between 1 and 500),
  request_key text not null,
  created_at timestamptz not null default now(),
  hidden_at timestamptz,
  unique(member_id,request_key)
);
create index if not exists comments_by_review on food_diary.comments(review_id,seq desc) where hidden_at is null;
create table if not exists food_diary.reports (
  id uuid primary key default gen_random_uuid(),
  reporter uuid not null references food_diary.members,
  entity_type text not null check(entity_type in ('review','member','comment','store','menu')),
  entity_id uuid not null,
  reason text not null check(length(trim(reason)) between 1 and 1000),
  request_key text not null,
  status text not null default 'pending' check(status in ('pending','closed')),
  created_at timestamptz not null default now(),
  unique(reporter,request_key)
);
revoke all on food_diary.follows,food_diary.likes,food_diary.comments,food_diary.reports from public,anon,authenticated;

create table if not exists food_diary.blocks (
  blocker uuid not null references food_diary.members,
  blocked uuid not null references food_diary.members,
  primary key(blocker,blocked),
  check(blocker<>blocked)
);
revoke all on food_diary.blocks from public,anon,authenticated;

create or replace function food_diary.blocked_pair(a uuid,b uuid)
returns boolean language sql stable set search_path='' as $$
  select exists(select from food_diary.blocks where (blocker=a and blocked=b) or (blocker=b and blocked=a))
$$;
revoke all on function food_diary.blocked_pair(uuid,uuid) from public,anon,authenticated;

create or replace function public.food_diary_block(member_input uuid, enabled_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid := food_diary.active_uid();
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if member_input is null or actor=member_input or enabled_input is null then raise sqlstate 'PT400'; end if;
  perform pg_advisory_xact_lock(hashtext(least(actor,member_input)::text),hashtext(greatest(actor,member_input)::text));
  if enabled_input then
    if not exists(select from food_diary.members where id=actor and profile_completed)
      or not exists(select from food_diary.members where id=member_input and profile_completed)
      then raise sqlstate 'PT404'; end if;
    insert into food_diary.blocks values(actor,member_input) on conflict do nothing;
    delete from food_diary.follows where (follower=actor and followed=member_input)
      or (follower=member_input and followed=actor);
    delete from food_diary.likes l using food_diary.reviews r where l.review_id=r.id and
      ((l.member_id=actor and r.member_id=member_input) or (l.member_id=member_input and r.member_id=actor));
  else
    delete from food_diary.blocks where blocker=actor and blocked=member_input;
  end if;
  return '{}'::jsonb;
end
$$;

create or replace function public.food_diary_blocks()
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,'nickname',m.nickname) order by m.nickname,m.id),'[]'::jsonb))
  from food_diary.blocks b join food_diary.members m on m.id=b.blocked where b.blocker=food_diary.active_uid()
$$;

-- Feed, detail and photo requests use this single visibility check.
create or replace function public.food_diary_feed(review_input uuid, region_input uuid, cursor_input text, query_input text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  cursor_time timestamptz;
  cursor_id uuid;
  term text := lower(trim(coalesce(query_input,'')));
begin
  if length(term)>120 then raise sqlstate 'PT400'; end if;
  if cursor_input is not null then
    if length(cursor_input)>100 or split_part(cursor_input,'|',3)<>'' then raise sqlstate 'PT400'; end if;
    begin
      cursor_time := split_part(cursor_input,'|',1)::timestamptz;
      cursor_id := split_part(cursor_input,'|',2)::uuid;
    exception when data_exception then raise sqlstate 'PT400';
    end;
  end if;
  return (
    with page as (
      select r.id,r.created_at,jsonb_strip_nulls(jsonb_build_object(
        'id',r.id,'memberId',m.id,'nickname',m.nickname,'storeId',s.id,'storeName',s.name,
        'menuId',u.id,'menuName',u.name,'stars',r.stars,'tags',r.tags,'body',r.body,
        'liked',exists(select from food_diary.likes l where l.review_id=r.id and l.member_id=food_diary.active_uid()),
        'likeCount',(select count(*) from food_diary.likes l where l.review_id=r.id
          and not food_diary.blocked_pair(food_diary.active_uid(),l.member_id)),
        'following',exists(select from food_diary.follows f where f.follower=food_diary.active_uid() and f.followed=m.id),
        'visibility','public','foodUploadId',r.food_asset_id,'createdAt',r.created_at
      )) as item
      from food_diary.reviews r join food_diary.members m on m.id=r.member_id
      join food_diary.stores s on s.id=r.store_id join food_diary.menus u on u.id=r.menu_id
      where r.deleted_at is null and r.hidden_at is null and r.visibility='public' and m.profile_completed
        and not food_diary.blocked_pair(food_diary.active_uid(),r.member_id)
        and (review_input is null or r.id=review_input)
        and (region_input is null or s.region_id=region_input)
        and (term='' or strpos(lower(m.nickname),term)>0 or strpos(lower(s.name),term)>0
          or strpos(lower(u.name),term)>0 or strpos(lower(s.address),term)>0)
        and (cursor_id is null or (r.created_at,r.id)<(cursor_time,cursor_id))
      order by r.created_at desc,r.id desc limit 21
    ), shown as (select * from page order by created_at desc,id desc limit 20)
    select jsonb_build_object('items',coalesce(jsonb_agg(item order by created_at desc,id desc),'[]'::jsonb),
      'nextCursor',case when (select count(*) from page)>20 then
        (select created_at::text || '|' || id::text from shown order by created_at,id limit 1) end)
    from shown
  );
end
$$;
revoke all on function public.food_diary_feed(uuid,uuid,text,text) from public;
grant execute on function public.food_diary_feed(uuid,uuid,text,text) to anon,authenticated;
revoke all on function public.food_diary_block(uuid,boolean),public.food_diary_blocks() from public,anon;
grant execute on function public.food_diary_block(uuid,boolean),public.food_diary_blocks() to authenticated;
-- social
create or replace function food_diary.visible_author(review_input uuid)
returns uuid language sql stable set search_path='' as $$
  select (public.food_diary_feed(review_input,null,null,null)->'items'->0->>'memberId')::uuid
    where review_input is not null
$$;
revoke all on function food_diary.visible_author(uuid) from public,anon,authenticated;

create or replace function public.food_diary_react(kind_input text,target_input uuid,enabled_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  other uuid;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if target_input is null or enabled_input is null or kind_input is null or kind_input not in ('follow','like')
    then raise sqlstate 'PT400'; end if;
  if not exists(select from food_diary.members where id=actor and profile_completed) then raise sqlstate 'PT403'; end if;
  if kind_input='follow' then
    if target_input=actor then raise sqlstate 'PT400'; end if;
    other:=target_input;
  else
    select member_id into other from food_diary.reviews where id=target_input for share;
    if not found then raise sqlstate 'PT404'; end if;
  end if;
  perform pg_advisory_xact_lock(hashtext(least(actor,other)::text),hashtext(greatest(actor,other)::text));
  if kind_input='follow' then
    if enabled_input then
      if food_diary.blocked_pair(actor,other) or not exists(select from food_diary.members where id=other and profile_completed)
        then raise sqlstate 'PT404'; end if;
      insert into food_diary.follows values(actor,other) on conflict do nothing;
    else
      delete from food_diary.follows where follower=actor and followed=other;
    end if;
  elsif enabled_input then
    if food_diary.visible_author(target_input) is null then raise sqlstate 'PT404'; end if;
    insert into food_diary.likes values(target_input,actor) on conflict do nothing;
  else
    delete from food_diary.likes where review_id=target_input and member_id=actor;
  end if;
  return '{}'::jsonb;
end
$$;

create or replace function public.food_diary_comments(review_input uuid,cursor_input text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  author uuid := food_diary.visible_author(review_input);
begin
  if author is null then raise sqlstate 'PT404'; end if;
  if cursor_input is not null and cursor_input !~ '^[1-9][0-9]{0,17}$' then raise sqlstate 'PT400'; end if;
  return (
    with page as (
      select c.seq,jsonb_build_object('id',c.id,'memberId',c.member_id,'nickname',m.nickname,'body',c.body) item
      from food_diary.comments c join food_diary.members m on m.id=c.member_id
      where c.review_id=review_input and c.hidden_at is null and (cursor_input is null or c.seq<cursor_input::bigint)
        and not food_diary.blocked_pair(food_diary.active_uid(),c.member_id)
        and not food_diary.blocked_pair(author,c.member_id)
      order by c.seq desc limit 21
    ), shown as (select * from page order by seq desc limit 20)
    select jsonb_build_object('items',coalesce(jsonb_agg(item order by seq desc),'[]'::jsonb),
      'nextCursor',case when (select count(*) from page)>20 then min(seq)::text end) from shown
  );
end
$$;

create or replace function public.food_diary_comment(review_input uuid,body_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  saved food_diary.comments;
  nickname_value text;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if body_input is null or length(trim(body_input)) not between 1 and 500 or body_input !~ '[^[:space:]]'
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  select nickname into nickname_value from food_diary.members where id=actor and profile_completed;
  if not found then raise sqlstate 'PT403'; end if;
  perform 1 from food_diary.reviews where id=review_input for share;
  if food_diary.visible_author(review_input) is null then raise sqlstate 'PT404'; end if;
  insert into food_diary.comments(member_id,review_id,body,request_key)
    values(actor,review_input,trim(body_input),key_input)
    on conflict(member_id,request_key) do nothing returning * into saved;
  if not found then
    select * into strict saved from food_diary.comments where member_id=actor and request_key=key_input;
    if saved.review_id<>review_input or saved.body<>trim(body_input) then raise sqlstate 'PT409'; end if;
    if saved.hidden_at is not null then raise sqlstate 'PT404'; end if;
  end if;
  return jsonb_build_object('id',saved.id,'memberId',actor,'nickname',nickname_value,'body',saved.body);
end
$$;

create or replace function public.food_diary_report(kind_input text,target_input uuid,reason_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := food_diary.active_uid();
  saved food_diary.reports;
  allowed boolean;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if target_input is null or reason_input is null or length(trim(reason_input)) not between 1 and 1000
    or reason_input !~ '[^[:space:]]' or key_input is null or length(key_input) not between 16 and 128
    then raise sqlstate 'PT400'; end if;
  if not exists(select from food_diary.members where id=actor and profile_completed) then raise sqlstate 'PT403'; end if;
  case kind_input
    when 'review' then allowed:=food_diary.visible_author(target_input) is not null;
    when 'comment' then allowed:=exists(select from food_diary.comments c
      where c.id=target_input and c.hidden_at is null and not food_diary.blocked_pair(actor,c.member_id)
        and food_diary.visible_author(c.review_id) is not null
        and not food_diary.blocked_pair(food_diary.visible_author(c.review_id),c.member_id));
    when 'member' then allowed:=exists(select from food_diary.members where id=target_input
      and profile_completed and not food_diary.blocked_pair(actor,target_input));
    when 'store' then allowed:=exists(select from food_diary.stores where id=target_input);
    when 'menu' then allowed:=exists(select from food_diary.menus where id=target_input);
    else raise sqlstate 'PT400';
  end case;
  if not allowed then raise sqlstate 'PT404'; end if;
  insert into food_diary.reports(reporter,entity_type,entity_id,reason,request_key)
    values(actor,kind_input,target_input,trim(reason_input),key_input)
    on conflict(reporter,request_key) do nothing returning * into saved;
  if not found then
    select * into strict saved from food_diary.reports where reporter=actor and request_key=key_input;
    if saved.entity_type<>kind_input or saved.entity_id<>target_input or saved.reason<>trim(reason_input)
      then raise sqlstate 'PT409'; end if;
  end if;
  return jsonb_build_object('id',saved.id,'status',saved.status);
end
$$;
revoke all on function public.food_diary_comments(uuid,text) from public;
grant execute on function public.food_diary_comments(uuid,text) to anon,authenticated;
revoke all on function public.food_diary_react(text,uuid,boolean),public.food_diary_comment(uuid,text,text),
  public.food_diary_report(text,uuid,text,text) from public,anon;
grant execute on function public.food_diary_react(text,uuid,boolean),public.food_diary_comment(uuid,text,text),
  public.food_diary_report(text,uuid,text,text) to authenticated;
-- moderation
alter table food_diary.reports add column if not exists version integer not null default 1;
alter table food_diary.reports add column if not exists queue_no bigint generated always as identity;
create unique index if not exists reports_queue on food_diary.reports(queue_no);
alter table food_diary.reviews add column if not exists hidden_by_report uuid references food_diary.reports;
alter table food_diary.comments add column if not exists hidden_by_report uuid references food_diary.reports;

create table if not exists food_diary.admin_audit (
  report_id uuid not null references food_diary.reports,
  version integer not null,
  actor uuid not null references food_diary.members,
  action text not null check(action in ('dismiss','hide','restore')),
  reason text not null check(length(trim(reason)) between 1 and 1000),
  request_key text not null,
  recorded_at timestamptz not null default now(),
  primary key(report_id,version),
  unique(actor,request_key)
);
revoke all on food_diary.admin_audit from public,anon,authenticated;

create or replace function public.food_diary_admin_reports(status_input text,cursor_input text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role in ('moderator','auditor'))
    then raise sqlstate 'PT403'; end if;
  if status_input is null or status_input not in ('pending','closed') or
    (cursor_input is not null and cursor_input !~ '^[1-9][0-9]{0,17}$') then raise sqlstate 'PT400'; end if;
  return (
    with page as (
      select * from food_diary.reports where status=status_input
        and (cursor_input is null or queue_no<cursor_input::bigint)
        order by queue_no desc limit 21
    ), shown as (select * from page order by queue_no desc limit 20)
    select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
      'id',p.id,'version',p.version,'status',p.status,'entityType',p.entity_type,
      'reason',p.reason,'createdAt',p.created_at,
      'content',case p.entity_type
        when 'review' then case when r.visibility='public' and r.deleted_at is null
          then concat(s.name,' · ',m.name,' · ',r.stars,'점 ',r.body) end
        when 'comment' then case when r.visibility='public' and r.deleted_at is null then c.body end
        when 'store' then (select name from food_diary.stores where id=p.entity_id)
        when 'menu' then (select name from food_diary.menus where id=p.entity_id)
        when 'member' then (select nickname from food_diary.members where id=p.entity_id)
      end,
      'photoComparison',case when p.entity_type='review' and p.status='pending'
        and r.visibility='public' and r.deleted_at is null and r.hidden_at is null
        and r.member_id<>food_diary.active_uid()
        and exists(select from food_diary.staff where member_id=food_diary.active_uid() and role='moderator')
        and not food_diary.blocked_pair(food_diary.active_uid(),r.member_id)
        then (select jsonb_build_object('reported',r.id,'candidate',other.id,
            'distance',bit_count(f.pattern_v1 # g.pattern_v1))
          from food_diary.food_assets f join food_diary.food_assets g on g.member_id=f.member_id
          join food_diary.reviews other on other.food_asset_id=g.id
          where f.id=r.food_asset_id and f.pattern_v1 is not null and g.pattern_v1 is not null
            and other.visit_id<>r.visit_id and other.visibility='public'
            and other.deleted_at is null and other.hidden_at is null
            and bit_count(f.pattern_v1 # g.pattern_v1)<=4
          order by bit_count(f.pattern_v1 # g.pattern_v1),other.created_at desc,other.id limit 1)
        end,
      'canRestore',coalesce(case when p.entity_type='comment' then c.hidden_by_report=p.id
        when p.entity_type='review' then r.hidden_by_report=p.id end,false),
      'history',coalesce((select jsonb_agg(jsonb_build_object('action',a.action,'reason',a.reason,
        'actor',a.actor,'recordedAt',a.recorded_at,'version',a.version) order by a.version)
        from food_diary.admin_audit a where a.report_id=p.id),'[]'::jsonb)
    ) order by p.queue_no desc),'[]'::jsonb),'nextCursor',
      case when (select count(*) from page)>20 then min(p.queue_no)::text end)
    from shown p
    left join food_diary.comments c on p.entity_type='comment' and p.entity_id=c.id
    left join food_diary.reviews r on r.id=case when p.entity_type='review' then p.entity_id else c.review_id end
    left join food_diary.stores s on s.id=r.store_id
    left join food_diary.menus m on m.id=r.menu_id
  );
end
$$;

create or replace function public.food_diary_moderate(
  report_input uuid, action_input text, reason_input text, version_input integer, key_input text
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  operator_id uuid := food_diary.active_uid();
  ticket food_diary.reports;
  prior food_diary.admin_audit;
  hiding boolean := action_input='hide';
begin
  perform 1 from food_diary.staff where member_id=operator_id and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if action_input is null or action_input not in ('dismiss','hide','restore')
    or reason_input is null or length(trim(reason_input)) not between 1 and 1000
    or reason_input !~ '[^[:space:]]' or version_input is null or version_input<1
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  select * into ticket from food_diary.reports where id=report_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  select * into prior from food_diary.admin_audit where actor=operator_id and request_key=key_input;
  if found then
    if prior.report_id<>report_input or prior.action<>action_input or prior.reason<>trim(reason_input)
      or prior.version<>version_input+1 then raise sqlstate 'PT409'; end if;
    return jsonb_build_object('id',report_input,'status','closed','version',prior.version);
  end if;
  if ticket.version<>version_input or (ticket.status='closed')<>(action_input='restore')
    then raise sqlstate 'PT409'; end if;
  if action_input<>'dismiss' then
    if ticket.entity_type='review' then
      update food_diary.reviews set hidden_at=case when hiding then now() end,
        hidden_by_report=case when hiding then report_input end
        where id=ticket.entity_id and ((hiding and hidden_at is null and visibility='public' and deleted_at is null)
          or (not hiding and hidden_by_report=report_input));
    elsif ticket.entity_type='comment' then
      update food_diary.comments set hidden_at=case when hiding then now() end,
        hidden_by_report=case when hiding then report_input end
        where id=ticket.entity_id and ((hiding and hidden_at is null) or (not hiding and hidden_by_report=report_input));
    else raise sqlstate 'PT400';
    end if;
    if not found then raise sqlstate 'PT409'; end if;
  end if;
  update food_diary.reports set status='closed',version=version+1 where id=report_input;
  insert into food_diary.admin_audit(report_id,version,actor,action,reason,request_key)
    values(report_input,version_input+1,operator_id,action_input,trim(reason_input),key_input);
  return jsonb_build_object('id',report_input,'status','closed','version',version_input+1);
exception when unique_violation then raise sqlstate 'PT409';
end
$$;
revoke all on function public.food_diary_admin_reports(text,text),
  public.food_diary_moderate(uuid,text,text,integer,text) from public,anon;
grant execute on function public.food_diary_admin_reports(text,text),
  public.food_diary_moderate(uuid,text,text,integer,text) to authenticated;
-- sanctions
alter table food_diary.admin_audit drop constraint if exists admin_audit_action_check;
alter table food_diary.admin_audit add constraint admin_audit_action_check
  check(action in ('dismiss','hide','restore','warn','restrict','revoke_xp','hold_xp','release_xp','accept','reject'));

create table if not exists food_diary.sanctions (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null unique references food_diary.reports,
  member_id uuid not null references food_diary.members,
  kind text not null check(kind in ('warn','restrict','revoke_xp')),
  reason text not null,
  created_at timestamptz not null default now(),
  days integer check(days between 1 and 365),
  expires_at timestamptz,
  visit_id uuid references food_diary.visits,
  xp integer,
  overturned_at timestamptz,
  check((kind='restrict')=(days is not null and expires_at is not null)),
  check((kind='revoke_xp')=(visit_id is not null and xp is not null))
);
create unique index if not exists one_active_reversal on food_diary.sanctions(visit_id)
  where kind='revoke_xp' and overturned_at is null;
create index if not exists member_sanctions on food_diary.sanctions(member_id,created_at desc);
create table if not exists food_diary.appeals (
  id uuid primary key default gen_random_uuid(),
  sanction_id uuid not null unique references food_diary.sanctions,
  member_id uuid not null references food_diary.members,
  reason text not null,
  request_key text not null,
  created_at timestamptz not null default now(),
  decision text check(decision in ('accept','reject')),
  decision_reason text,
  decided_at timestamptz,
  unique(member_id,request_key)
);
revoke all on food_diary.sanctions,food_diary.appeals from public,anon,authenticated;

-- The last decision on an open report determines whether XP is held.
-- Closing the report releases its hold in the same transaction.
create or replace view food_diary.active_xp_holds as
  select r.id report_id,v.visit_id,v.member_id
  from food_diary.reports r join food_diary.admin_audit a on a.report_id=r.id and a.version=r.version
  join food_diary.reviews v on v.id=r.entity_id
  where r.status='pending' and r.entity_type='review' and a.action='hold_xp';
revoke all on food_diary.active_xp_holds from public,anon,authenticated;

create or replace view food_diary.excluded_visit_xp as
  select visit_id from food_diary.active_xp_holds
  union all select visit_id from food_diary.sanctions where kind='revoke_xp' and overturned_at is null;
revoke all on food_diary.excluded_visit_xp from public,anon,authenticated;

create or replace function public.food_diary_hold_xp(report_input uuid,action_input text,
  reason_input text,version_input integer,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  ticket food_diary.reports;
  prior food_diary.admin_audit;
  target food_diary.reviews;
begin
  perform 1 from food_diary.staff where member_id=actor and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if action_input is null or action_input not in ('hold_xp','release_xp') or version_input is null
    or version_input<1 or coalesce(length(key_input),0) not between 16 and 128
    or reason_input is null or reason_input !~ '[^[:space:]]' or length(reason_input)>1000
    then raise sqlstate 'PT400'; end if;
  select * into ticket from food_diary.reports where id=report_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  select * into prior from food_diary.admin_audit where admin_audit.actor=food_diary.active_uid() and request_key=key_input;
  if found then
    if (prior.report_id,prior.version,prior.action,prior.reason) is distinct from
      (report_input,version_input+1,action_input,trim(reason_input)) then raise sqlstate 'PT409'; end if;
    return jsonb_build_object('id',ticket.id,'status','pending','version',prior.version);
  end if;
  if ticket.entity_type<>'review' then raise sqlstate 'PT400'; end if;
  if ticket.status<>'pending' or ticket.version<>version_input then raise sqlstate 'PT409'; end if;
  select * into target from food_diary.reviews where id=ticket.entity_id;
  if not found then raise sqlstate 'PT404'; end if;
  if target.member_id=actor then raise sqlstate 'PT403'; end if;
  perform 1 from food_diary.visits where id=target.visit_id for update;
  if action_input='hold_xp' then
    if target.deleted_at is not null or target.hidden_at is not null or target.visibility<>'public'
      or exists(select from food_diary.excluded_visit_xp where visit_id=target.visit_id)
      or (select coalesce(sum(delta),0) from food_diary.visit_xp_ledger where visit_id=target.visit_id)<=0
      then raise sqlstate 'PT409'; end if;
  elsif not exists(select from food_diary.active_xp_holds where report_id=ticket.id) then
    raise sqlstate 'PT409';
  end if;
  update food_diary.reports set version=version+1 where id=ticket.id;
  insert into food_diary.admin_audit(report_id,version,actor,action,reason,request_key)
    values(ticket.id,ticket.version+1,actor,action_input,trim(reason_input),key_input);
  return jsonb_build_object('id',ticket.id,'status','pending','version',ticket.version+1);
exception when unique_violation then raise sqlstate 'PT409';
end $$;
revoke all on function public.food_diary_hold_xp(uuid,text,text,integer,text) from public,anon;
grant execute on function public.food_diary_hold_xp(uuid,text,text,integer,text) to authenticated;

-- Enforce restrictions even when a client uses the Supabase RPC directly.
create or replace function food_diary.guard_community_write()
returns trigger language plpgsql security definer set search_path='' as $$
declare actor uuid;
begin
  if tg_table_name='reviews' then
    if new.visibility<>'public' then return new; end if;
    if tg_op='UPDATE' and old.visibility='public' then return new; end if;
    actor:=new.member_id;
  elsif tg_table_name='follows' then actor:=new.follower;
  else actor:=new.member_id;
  end if;
  if exists(select from food_diary.sanctions where member_id=actor and kind='restrict'
    and overturned_at is null and expires_at>now()) then raise sqlstate 'PT423'; end if;
  return new;
end
$$;
revoke all on function food_diary.guard_community_write() from public,anon,authenticated;
create or replace trigger guard_publications before insert or update of visibility on food_diary.reviews
  for each row execute function food_diary.guard_community_write();
create or replace trigger guard_comments before insert on food_diary.comments
  for each row execute function food_diary.guard_community_write();
create or replace trigger guard_likes before insert on food_diary.likes
  for each row execute function food_diary.guard_community_write();
create or replace trigger guard_follows before insert on food_diary.follows
  for each row execute function food_diary.guard_community_write();

create or replace function public.food_diary_sanction(report_input uuid,action_input text,reason_input text,
  version_input integer,key_input text,days_input integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  ticket food_diary.reports;
  prior food_diary.admin_audit;
  target uuid;
  visit uuid;
  amount integer;
begin
  perform 1 from food_diary.staff where member_id=food_diary.active_uid() and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if action_input is null or action_input not in ('warn','restrict','revoke_xp')
    or reason_input is null or reason_input !~ '[^[:space:]]' or length(reason_input)>1000
    or key_input is null or length(key_input) not between 16 and 128 or version_input is null
    or (action_input='restrict')<>(days_input is not null) or days_input not between 1 and 365
    then raise sqlstate 'PT400'; end if;
  select * into ticket from food_diary.reports where id=report_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  select * into prior from food_diary.admin_audit where actor=food_diary.active_uid() and request_key=key_input;
  if found then
    if prior.report_id<>report_input or prior.version<>version_input+1 or prior.action<>action_input
      or prior.reason<>trim(reason_input) or days_input is distinct from
        (select days from food_diary.sanctions where report_id=report_input)
      then raise sqlstate 'PT409'; end if;
    return jsonb_build_object('id',report_input,'status','closed','version',prior.version);
  end if;
  if ticket.status<>'pending' or ticket.version<>version_input then raise sqlstate 'PT409'; end if;
  case ticket.entity_type
    when 'review' then select member_id,visit_id into target,visit from food_diary.reviews where id=ticket.entity_id;
    when 'comment' then select member_id into target from food_diary.comments where id=ticket.entity_id;
    when 'member' then target:=ticket.entity_id;
    else raise sqlstate 'PT400';
  end case;
  if target is null or target=food_diary.active_uid() then raise sqlstate 'PT403'; end if;
  if action_input='revoke_xp' then
    if visit is null then raise sqlstate 'PT400'; end if;
    perform 1 from food_diary.visits where id=visit and member_id=target for update;
    select sum(delta) into amount from food_diary.visit_xp_ledger where visit_id=visit;
    if coalesce(amount,0)<=0 then raise sqlstate 'PT409'; end if;
  end if;
  insert into food_diary.sanctions(report_id,member_id,kind,reason,days,expires_at,visit_id,xp)
    values(report_input,target,action_input,trim(reason_input),days_input,now()+days_input*interval '24 hours',
      case when action_input='revoke_xp' then visit end,amount);
  update food_diary.reports set status='closed',version=version+1 where id=report_input;
  insert into food_diary.admin_audit(report_id,version,actor,action,reason,request_key)
    values(report_input,version_input+1,food_diary.active_uid(),action_input,trim(reason_input),key_input);
  return jsonb_build_object('id',report_input,'status','closed','version',version_input+1);
exception when unique_violation then raise sqlstate 'PT409';
end
$$;

create or replace function public.food_diary_sanctions(admin_input boolean)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401'; end if;
  if admin_input and not exists(select from food_diary.staff where member_id=food_diary.active_uid())
    then raise sqlstate 'PT403'; end if;
  return (select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'kind',s.kind,'reason',s.reason,'createdAt',s.created_at,'expiresAt',s.expires_at,
    'xp',s.xp,'appealId',a.id,'appeal',a.reason,'decision',a.decision,'decisionReason',a.decision_reason,
    'expired',s.expires_at<=now(),'version',r.version)
    order by s.created_at desc,s.id),'[]'::jsonb))
    from food_diary.sanctions s join food_diary.reports r on r.id=s.report_id
    left join food_diary.appeals a on s.id=a.sanction_id
    where case when admin_input then a.id is not null and a.decision is null else s.member_id=food_diary.active_uid() end);
end
$$;

create or replace function public.food_diary_appeal(sanction_input uuid,reason_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401'; end if;
  if reason_input is null or length(reason_input)>1000 or reason_input !~ '[^[:space:]]'
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  if not exists(select from food_diary.sanctions where id=sanction_input and member_id=food_diary.active_uid())
    then raise sqlstate 'PT404'; end if;
  insert into food_diary.appeals(sanction_id,member_id,reason,request_key)
    values(sanction_input,food_diary.active_uid(),trim(reason_input),key_input) on conflict do nothing returning id into result;
  if not found then
    select id into result from food_diary.appeals where member_id=food_diary.active_uid() and request_key=key_input
      and sanction_id=sanction_input and reason=trim(reason_input);
    if not found then raise sqlstate 'PT409'; end if;
  end if;
  return jsonb_build_object('id',result,'status','pending');
end
$$;

create or replace function public.food_diary_decide_appeal(appeal_input uuid,action_input text,
  reason_input text,version_input integer,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  appeal food_diary.appeals;
  ticket uuid;
  prior food_diary.admin_audit;
begin
  perform 1 from food_diary.staff where member_id=food_diary.active_uid() and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if action_input is null or action_input not in ('accept','reject') or version_input is null
    or reason_input is null or length(reason_input)>1000 or reason_input !~ '[^[:space:]]'
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  select * into appeal from food_diary.appeals where id=appeal_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  if appeal.member_id=food_diary.active_uid() then raise sqlstate 'PT403'; end if;
  select report_id into ticket from food_diary.sanctions where id=appeal.sanction_id;
  select * into prior from food_diary.admin_audit where actor=food_diary.active_uid() and request_key=key_input;
  if found then
    if prior.report_id<>ticket or prior.action<>action_input or prior.reason<>trim(reason_input)
      or prior.version<>version_input+1 then raise sqlstate 'PT409'; end if;
  else
    if appeal.decision is not null then raise sqlstate 'PT409'; end if;
    update food_diary.reports set version=version+1 where id=ticket and version=version_input;
    if not found then raise sqlstate 'PT409'; end if;
    update food_diary.appeals set decision=action_input,decision_reason=trim(reason_input),decided_at=now()
      where id=appeal_input;
    if action_input='accept' then
      update food_diary.sanctions set overturned_at=now() where id=appeal.sanction_id;
    end if;
    insert into food_diary.admin_audit(report_id,version,actor,action,reason,request_key)
      values(ticket,version_input+1,food_diary.active_uid(),action_input,trim(reason_input),key_input);
  end if;
  return jsonb_build_object('id',appeal_input,'status',action_input);
exception when unique_violation then raise sqlstate 'PT409';
end
$$;
revoke all on function public.food_diary_sanction(uuid,text,text,integer,text,integer),
 public.food_diary_sanctions(boolean),public.food_diary_appeal(uuid,text,text),
 public.food_diary_decide_appeal(uuid,text,text,integer,text) from public,anon;
grant execute on function public.food_diary_sanction(uuid,text,text,integer,text,integer),
 public.food_diary_sanctions(boolean),public.food_diary_appeal(uuid,text,text),
 public.food_diary_decide_appeal(uuid,text,text,integer,text) to authenticated;
-- verification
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
-- rankings
-- A store points to a neighborhood. Only an operator may maintain this hierarchy.
create table if not exists food_diary.regions (
  id uuid primary key default gen_random_uuid(),
  name text not null check(length(trim(name)) between 1 and 80),
  depth integer not null check(depth between 1 and 3),
  parent_id uuid,
  parent_depth integer generated always as (depth-1) stored,
  unique(id,depth),
  foreign key(parent_id,parent_depth) references food_diary.regions(id,depth),
  check((depth=1)=(parent_id is null))
);
create unique index if not exists region_names on food_diary.regions(parent_id,name) nulls not distinct;
create table if not exists food_diary.visit_regions (
  visit_id uuid primary key references food_diary.visits,
  neighborhood uuid not null references food_diary.regions,
  district uuid not null references food_diary.regions,
  province uuid not null references food_diary.regions
);
revoke all on food_diary.regions,food_diary.visit_regions from public,anon,authenticated;

create or replace function food_diary.snapshot_region()
returns trigger language plpgsql set search_path='' as $$
begin
  insert into food_diary.visit_regions(visit_id,neighborhood,district,province)
    select new.id,n.id,d.id,d.parent_id from food_diary.stores s
    join food_diary.regions n on n.id=s.region_id and n.depth=3
    join food_diary.regions d on d.id=n.parent_id where s.id=new.store_id;
  return new;
end $$;
drop trigger if exists snapshot_region on food_diary.visits;
create trigger snapshot_region after insert on food_diary.visits
  for each row execute function food_diary.snapshot_region();

-- Republishing after settlement cannot add a new score to a closed period.
alter table food_diary.reviews add column if not exists public_since timestamptz;
update food_diary.reviews set public_since=created_at where visibility='public' and public_since is null;
create or replace function food_diary.mark_public()
returns trigger language plpgsql set search_path='' as $$
begin
  if new.visibility='private' then new.public_since:=null;
  elsif tg_op='INSERT' or old.visibility<>'public' then new.public_since:=now();
  end if;
  return new;
end $$;
drop trigger if exists mark_public on food_diary.reviews;
create trigger mark_public before insert or update of visibility on food_diary.reviews
  for each row execute function food_diary.mark_public();
create index if not exists public_visit_scores on food_diary.reviews(visit_id,public_since)
  where visibility='public' and deleted_at is null and hidden_at is null;
create index if not exists verified_dates on food_diary.visits(activity_date,member_id)
  where verification='verified';

create or replace function food_diary.rank_scores(starts date,ends date,region uuid)
returns table(member_id uuid,xp bigint,place bigint)
language sql stable set search_path='' as $$
  with bounds as (select ((ends+2)::timestamp at time zone 'Asia/Seoul') as cutoff),
  points as (
    select v.member_id,sum(l.delta) as xp from food_diary.visits v
    cross join bounds b
    join food_diary.visit_xp_ledger l on l.visit_id=v.id
    left join food_diary.visit_regions a on a.visit_id=v.id
    join food_diary.members m on m.id=v.member_id and m.profile_completed
    where v.verification='verified' and v.activity_date>=starts and v.activity_date<ends
      and (region is null or region in (a.neighborhood,a.district,a.province))
      and not exists(select from food_diary.excluded_visit_xp x where x.visit_id=v.id)
      and exists(select from food_diary.visit_xp_ledger g where g.visit_id=v.id
        and g.event_type='gps_bonus' and g.created_at<b.cutoff)
      and exists(select from food_diary.reviews r where r.visit_id=v.id and r.visibility='public'
        and r.deleted_at is null and r.hidden_at is null and r.public_since<b.cutoff)
    group by v.member_id having sum(l.delta)>0
  )
  select p.member_id,p.xp,rank() over(order by p.xp desc) from points p
$$;

create or replace function food_diary.weekly_rank(actor uuid,today date)
returns jsonb language sql stable set search_path='' as $$
  with area as (
    select a.neighborhood id,r.name from food_diary.visits v
      join food_diary.visit_regions a on a.visit_id=v.id
      join food_diary.regions r on r.id=a.neighborhood
    where v.member_id=actor and v.verification='verified'
    order by v.activity_date desc,v.created_at desc,v.id limit 1
  ), week as (select date_trunc('week',today::timestamp)::date as start_day)
  select jsonb_build_object('name',coalesce((select name from area),'전국'),
    'regionId',(select id from area),'rank',(
      select place from week w cross join lateral food_diary.rank_scores(w.start_day,w.start_day+7,(select id from area))
      where member_id=actor))
$$;

create or replace function public.food_diary_regions(parent_input uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name)
    order by name,id),'[]'::jsonb)) from food_diary.regions where parent_id is not distinct from parent_input
$$;

create or replace function public.food_diary_rankings(period_input text,region_input uuid,date_input date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  today date := (now() at time zone 'Asia/Seoul')::date;
  anchor_day date := coalesce(date_input,today);
  starts date := '-infinity';
  ends date := 'infinity';
  stage text;
begin
  if period_input is null or period_input not in ('week','month','all') or not isfinite(anchor_day)
    or anchor_day>today or anchor_day<date '0001-01-01' then raise sqlstate 'PT400'; end if;
  if region_input is not null and not exists(select from food_diary.regions where id=region_input)
    then raise sqlstate 'PT404'; end if;
  if period_input<>'all' then
    starts:=date_trunc(period_input,anchor_day::timestamp)::date;
    ends:=case when period_input='week' then starts+7 else (starts+interval '1 month')::date end;
  end if;
  stage:=case when today<ends then 'open' when today<ends+2 then 'provisional' else 'final' end;
  return jsonb_build_object('updatedAt',now(),'settlement',stage,'entries',(
    select coalesce(jsonb_agg(jsonb_build_object('rank',s.place,'memberId',s.member_id,
      'nickname',m.nickname,'xp',s.xp) order by s.place,s.member_id),'[]'::jsonb)
    from food_diary.rank_scores(starts,ends,region_input) s join food_diary.members m on m.id=s.member_id
    where not food_diary.blocked_pair(food_diary.active_uid(),s.member_id)));
end $$;
revoke all on function food_diary.snapshot_region(),food_diary.mark_public(),food_diary.rank_scores(date,date,uuid),
  food_diary.weekly_rank(uuid,date),public.food_diary_regions(uuid),public.food_diary_rankings(text,uuid,date)
  from public,anon,authenticated;
grant execute on function public.food_diary_regions(uuid),public.food_diary_rankings(text,uuid,date) to anon,authenticated;
-- menu-boards
create table if not exists food_diary.menu_boards (
  id uuid primary key,
  candidate_id uuid not null references food_diary.menu_candidates,
  position integer not null check(position between 1 and 6),
  sha256 text not null unique check(sha256 ~ '^[0-9a-f]{64}$'),
  unique(candidate_id,position)
);
revoke all on food_diary.menu_boards from public,anon,authenticated;
alter table food_diary.menu_decisions add column if not exists moderator_id uuid references food_diary.members;
alter table food_diary.menu_decisions add column if not exists reason text;
alter table food_diary.menu_decisions add column if not exists decision_key text;
create unique index if not exists menu_moderator_key on food_diary.menu_decisions(moderator_id,decision_key);

create or replace function public.food_diary_submit_board(store_input uuid,name_input text,
  price_input integer,boards_input jsonb,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  prior food_diary.menu_candidates;
  candidate uuid;
  signing_key text;
  board jsonb;
  ids uuid[]:='{}';
  uploaded uuid;
  digest text;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if coalesce(length(trim(name_input)),0) not between 1 and 120 or price_input<0
    or coalesce(length(key_input),0) not between 16 and 128
    or jsonb_typeof(boards_input) is distinct from 'array' then raise sqlstate 'PT400'; end if;
  if jsonb_array_length(boards_input)>6 then raise sqlstate 'PT400'; end if;
  perform 1 from food_diary.members where id=actor and profile_completed for no key update;
  if not found then raise sqlstate 'PT403'; end if;
  if not exists(select from food_diary.stores where id=store_input) then raise sqlstate 'PT404'; end if;
  select secret into signing_key from food_diary.photo_signing;
  for board in select value from jsonb_array_elements(boards_input) loop
    uploaded:=(board->>'id')::uuid;
    digest:=board->>'hash_input';
    if uploaded is null or uploaded=any(ids) or digest is null or digest !~ '^[a-f0-9]{64}$'
      then raise sqlstate 'PT400'; end if;
    if signing_key is null or (board->>'proof_input') is distinct from encode(extensions.hmac(
      'menu:'||actor||':'||uploaded||':'||digest,signing_key,'sha256'),'hex') then raise sqlstate 'PT403'; end if;
    ids:=array_append(ids,uploaded);
  end loop;
  select * into prior from food_diary.menu_candidates where contributor_id=actor and request_key=key_input;
  if found then
    if (prior.store_id,prior.name,prior.price_krw) is distinct from (store_input,trim(name_input),price_input)
      or ids<>array(select id from food_diary.menu_boards where candidate_id=prior.id order by position)
      then raise sqlstate 'PT409'; end if;
    candidate:=prior.id;
  else
    if exists(select from food_diary.sanctions where member_id=actor and kind='restrict'
      and overturned_at is null and expires_at>now()) then raise sqlstate 'PT423'; end if;
    perform pg_advisory_xact_lock(hashtext(store_input::text),hashtext(lower(trim(name_input))));
    if exists(select from food_diary.menu_candidates c where c.store_id=store_input and c.contributor_id=actor
      and lower(trim(c.name))=lower(trim(name_input)) and c.price_krw is not distinct from price_input
      and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id)) then raise sqlstate 'PT409'; end if;
    insert into food_diary.menu_candidates(store_id,contributor_id,name,price_krw,request_key)
      values(store_input,actor,trim(name_input),price_input,key_input) returning id into candidate;
    insert into food_diary.menu_boards(id,candidate_id,position,sha256)
      select (item->>'id')::uuid,candidate,seq,item->>'hash_input'
      from jsonb_array_elements(boards_input) with ordinality as t(item,seq);
  end if;
  return jsonb_build_object('id',candidate,'status',coalesce((select case when approved then 'accepted'
    else 'rejected' end from food_diary.menu_decisions where candidate_id=candidate),'pending'));
exception when unique_violation then raise sqlstate 'PT409';
  when invalid_text_representation then raise sqlstate 'PT400';
end $$;

create or replace function public.food_diary_board_owner(photo_input uuid)
returns uuid language sql stable security definer set search_path='' as $$
  select c.contributor_id from food_diary.menu_boards b join food_diary.menu_candidates c on c.id=b.candidate_id
    where b.id=photo_input and (c.contributor_id=food_diary.active_uid() or (
      exists(select from food_diary.staff where member_id=food_diary.active_uid() and role='moderator')
      and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id)))
$$;

create or replace function public.food_diary_menu_queue()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role='moderator')
    then raise sqlstate 'PT403'; end if;
  return jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(q) order by q."createdAt",q.id) from (
    select c.id,c.created_at as "createdAt",s.name as "storeName",s.address,s.state as "storeState",c.name,c.price_krw as "priceKrw",
      array(select id from food_diary.menu_boards where candidate_id=c.id order by position) as "boardIds",
      (select count(*) from food_diary.menu_votes where candidate_id=c.id and agrees) as agreements,
      (select count(*) from food_diary.menu_votes where candidate_id=c.id and not agrees) as disagreements
    from food_diary.menu_candidates c join food_diary.stores s on s.id=c.store_id
    where c.contributor_id<>food_diary.active_uid() and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id)
    order by c.created_at,c.id limit 20
  ) q),'[]'::jsonb));
end $$;

create or replace function public.food_diary_decide_menu(candidate_input uuid,approve_input boolean,reason_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  author_id uuid;
  prior food_diary.menu_decisions;
begin
  perform 1 from food_diary.staff where member_id=actor and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if coalesce(length(key_input),0) not between 16 and 128 or approve_input is null or coalesce(length(trim(reason_input)),0) not between 1 and 500 then raise sqlstate 'PT400'; end if;
  select contributor_id into author_id from food_diary.menu_candidates where id=candidate_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  if author_id=actor then raise sqlstate 'PT403'; end if;
  select * into prior from food_diary.menu_decisions where candidate_id=candidate_input;
  if found then
    if (prior.moderator_id,prior.approved,prior.reason) is distinct from (actor,approve_input,trim(reason_input))
      then raise sqlstate 'PT409'; end if;
  else
    perform food_diary.review_menu_candidate(candidate_input,approve_input);
    update food_diary.menu_decisions set moderator_id=actor,reason=trim(reason_input),decision_key=key_input where candidate_id=candidate_input;
  end if;
  return jsonb_build_object('id',candidate_input,'status',case when approve_input then 'accepted' else 'rejected' end);
exception when unique_violation then raise sqlstate 'PT409';
end $$;
revoke all on function public.food_diary_submit_board(uuid,text,integer,jsonb,text),public.food_diary_board_owner(uuid),
  public.food_diary_menu_queue(),public.food_diary_decide_menu(uuid,boolean,text,text) from public,anon;
grant execute on function public.food_diary_submit_board(uuid,text,integer,jsonb,text),public.food_diary_board_owner(uuid),
  public.food_diary_menu_queue(),public.food_diary_decide_menu(uuid,boolean,text,text) to authenticated;
-- growth
-- Each credit is permanent across retries, review deletion and version changes.
create table if not exists food_diary.record_mission_credits (
  member_id uuid not null references food_diary.members,
  mission text not null,
  period_start date not null,
  rule_version integer not null,
  xp integer not null check(xp > 0),
  created_at timestamptz not null default now(),
  primary key(member_id, mission, period_start)
);
revoke all on food_diary.record_mission_credits from public, anon, authenticated;
create index if not exists review_record_days on food_diary.reviews(member_id,created_at)
  where deleted_at is null;

create or replace function food_diary.record_missions(actor uuid, today date)
returns table(code text, label text, starts date, target integer, reward integer, progress integer, version integer)
language sql stable set search_path = '' as $$
  with rules(code,label,starts,target,reward,version) as (values
    ('daily_record','오늘 음식 기록',today,1,10,1),
    ('weekly_days','이번 주 3일 기록',date_trunc('week',today::timestamp)::date,3,100,1),
    ('monthly_days','이번 달 10일 기록',date_trunc('month',today::timestamp)::date,10,200,1)
  ), days as (
    select distinct (created_at at time zone 'Asia/Seoul')::date as day
    from food_diary.reviews where member_id = actor and deleted_at is null
      and created_at >= ((select min(starts) from rules)::timestamp at time zone 'Asia/Seoul')
      and created_at < ((today+1)::timestamp at time zone 'Asia/Seoul')
  )
  select r.code,r.label,r.starts,r.target,r.reward,
    case when c.member_id is not null then r.target
      else least(r.target,(select count(*)::integer from days where day >= r.starts)) end,
    r.version
  from rules r left join food_diary.record_mission_credits c on
    c.member_id = actor and c.mission = r.code and c.period_start = r.starts
  order by r.target
$$;

-- Rules v1. One visit contributes on its first review day, even if later
-- reviews are added in a different period. Multiple visits share a store.
create index if not exists first_review_day on food_diary.reviews(visit_id,created_at);
create or replace function food_diary.exploration_missions(actor uuid,today date)
returns table(code text,label text,starts date,target integer,reward integer,progress integer,version integer)
language sql stable set search_path='' as $$
  with rules(code,label,starts,target,reward,version) as (values
    ('weekly_board','이번 주 새 메뉴판 승인',date_trunc('week',today::timestamp)::date,1,50,1),
    ('weekly_stores','이번 주 식당 3곳 기록',date_trunc('week',today::timestamp)::date,3,50,1),
    ('monthly_stores','이번 달 식당 10곳 기록',date_trunc('month',today::timestamp)::date,10,300,1),
    ('monthly_contributions','이번 달 서로 다른 메뉴 10개 승인',date_trunc('month',today::timestamp)::date,10,300,1)
  ), places as (
    select distinct food_diary.store_identity(r.store_id) as store_id,(r.created_at at time zone 'Asia/Seoul')::date as day
    from food_diary.reviews r where r.member_id=actor
      and r.created_at >= ((select min(starts) from rules)::timestamp at time zone 'Asia/Seoul')
      and r.created_at < ((today+1)::timestamp at time zone 'Asia/Seoul')
      and not exists(select from food_diary.reviews prev where prev.visit_id=r.visit_id and prev.created_at<r.created_at)
      and exists(select from food_diary.reviews live where live.visit_id=r.visit_id
        and live.deleted_at is null and live.hidden_at is null
        and live.created_at < ((today+1)::timestamp at time zone 'Asia/Seoul'))
  )
  select x.code,x.label,x.starts,x.target,x.reward,
    case when c.member_id is not null then x.target
      when x.code='weekly_board' then (exists(
        select from food_diary.menu_decisions d join food_diary.menu_candidates m on m.id=d.candidate_id
          join food_diary.menu_boards b on b.candidate_id=m.id
        where m.contributor_id=actor and d.approved
          and d.reviewed_at >= (x.starts::timestamp at time zone 'Asia/Seoul')
          and d.reviewed_at < ((today+1)::timestamp at time zone 'Asia/Seoul')))::integer
      when x.code='monthly_contributions' then least(x.target,(
        select count(distinct d.menu_id)::integer from food_diary.menu_decisions d
        join food_diary.menu_candidates m on m.id=d.candidate_id
        where m.contributor_id=actor and d.approved
          and d.reviewed_at >= (x.starts::timestamp at time zone 'Asia/Seoul')
          and d.reviewed_at < ((today+1)::timestamp at time zone 'Asia/Seoul')))
      else least(x.target,(select count(distinct store_id)::integer from places where day>=x.starts))
    end,x.version
  from rules x left join food_diary.record_mission_credits c on
    c.member_id=actor and c.mission=x.code and c.period_start=x.starts
$$;

-- An approval may happen after the contributor left the app.
create or replace function food_diary.credit_contributor()
returns trigger language plpgsql set search_path='' as $$
declare
  actor uuid;
  day date := (new.reviewed_at at time zone 'Asia/Seoul')::date;
begin
  select m.id into actor from food_diary.members m join food_diary.menu_candidates c
    on c.contributor_id=m.id where c.id=new.candidate_id for no key update of m;
  if found then
    insert into food_diary.record_mission_credits(member_id,mission,period_start,rule_version,xp)
      select actor,code,starts,version,reward from food_diary.exploration_missions(actor,day)
      where code in ('monthly_contributions','weekly_board') and progress>=target on conflict do nothing;
  end if;
  return new;
end $$;
drop trigger if exists credit_contributor on food_diary.menu_decisions;
create trigger credit_contributor after insert on food_diary.menu_decisions
  for each row when (new.approved) execute function food_diary.credit_contributor();

-- Operators can group synonymous menu names under a single specialty.
alter table food_diary.menus add column if not exists specialty text
  check(length(trim(specialty)) between 1 and 40);
create or replace function food_diary.specialties(actor uuid)
returns table(field text,places integer,target integer,version integer)
language sql stable set search_path='' as $$
  select lower(trim(coalesce(m.specialty,m.name))),count(distinct food_diary.store_identity(v.store_id))::integer,3,1
  from food_diary.visits v join food_diary.reviews r on r.visit_id=v.id
  join food_diary.menus m on m.id=r.menu_id
  where v.member_id=actor and v.verification='verified' and r.deleted_at is null and r.hidden_at is null
    and not exists(select from food_diary.excluded_visit_xp s where s.visit_id=v.id)
    and not exists(select from food_diary.visit_xp_ledger l where l.visit_id=v.id and l.event_type='revoked')
  group by 1
$$;
revoke all on function food_diary.exploration_missions(uuid,date),food_diary.specialties(uuid),
  food_diary.credit_contributor() from public,anon,authenticated;

create or replace function food_diary.credit_record_missions(actor uuid, today date)
returns integer language plpgsql set search_path = '' as $$
declare
  credited integer;
begin
  perform 1 from food_diary.members where id = actor for no key update;
  with awarded as (
    insert into food_diary.record_mission_credits(member_id,mission,period_start,rule_version,xp)
      select actor,code,starts,version,reward
      from (
        select * from food_diary.record_missions(actor,today)
        union all select * from food_diary.exploration_missions(actor,today)
      ) rules
      where progress >= target on conflict do nothing returning xp
  ) select coalesce(sum(xp),0) into credited from awarded;
  return credited;
end
$$;

create or replace function food_diary.level_for_xp(total bigint)
returns integer language sql immutable set search_path = '' as $$
  select max(n+1) from generate_series(0,99) n
  where ceil(50*n*n + 0.5*n*n*n) <= greatest(0,total)
$$;
revoke all on function food_diary.level_for_xp(bigint),food_diary.record_missions(uuid,date),
  food_diary.credit_record_missions(uuid,date) from public,anon,authenticated;

create or replace function public.food_diary_progress()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  actor uuid := food_diary.active_uid();
  today date := (now() at time zone 'Asia/Seoul')::date;
  total bigint;
  contributions bigint;
  lvl integer;
  specialties jsonb;
  featured text;
  earned jsonb;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  select coalesce(sum(xp),0) into contributions from food_diary.contribution_credits where member_id=actor;
  select greatest(0,contributions +
    coalesce((select sum(l.delta) from food_diary.visit_xp_slots s
      join food_diary.visit_xp_ledger l on l.visit_id = s.visit_id where s.member_id = actor
        and not exists(select from food_diary.excluded_visit_xp x where x.visit_id=s.visit_id)),0)
    + coalesce((select sum(xp) from food_diary.record_mission_credits where member_id = actor),0))
    into total;
  lvl := food_diary.level_for_xp(total);
  select coalesce(jsonb_agg(jsonb_build_object('name',field,'current',places,'target',target,'version',version)
      order by places desc,field),'[]'::jsonb),
    (array_agg(field||' 전문가' order by places desc,field) filter(where places>=target))[1],
    coalesce(jsonb_agg(field||' 전문가' order by places desc,field) filter(where places>=target),'[]'::jsonb)
    into specialties,featured,earned from food_diary.specialties(actor);
  return jsonb_build_object('xp',total,'contributionXp',contributions,'level',lvl,
    'nextLevelXp',case when lvl < 100 then ceil(50*lvl*lvl+0.5*lvl*lvl*lvl)::integer end,
    'weeklyRank',food_diary.weekly_rank(actor,today),
    'heldXp',(select coalesce(sum(l.delta),0) from food_diary.active_xp_holds h
      join food_diary.visit_xp_ledger l on l.visit_id=h.visit_id where h.member_id=actor
      and not exists(select from food_diary.sanctions x where x.visit_id=h.visit_id
        and x.kind='revoke_xp' and x.overturned_at is null)),
    'todaySlotsUsed',(select count(*) from food_diary.visit_xp_slots where member_id=actor and activity_date=today),
    'specialties',specialties,
    'title',coalesce(featured,(select case max(case mission when 'monthly_days' then 2 when 'weekly_days' then 1 end)
      when 2 then '한 달의 기록가' when 1 then '꾸준한 기록가' end
      from food_diary.record_mission_credits where member_id=actor)),
    'badges',(select coalesce(jsonb_agg(b.label order by b.priority),'[]'::jsonb)
      from (values ('daily_record','첫 음식 기록',1),('weekly_days','한 주 3일',2),
        ('monthly_days','한 달 10일',3),('weekly_stores','한 주 식당 3곳',4),
        ('monthly_stores','한 달 식당 10곳',5),('monthly_contributions','메뉴 기여자',6),('weekly_board','메뉴판 기여자',7)) b(code,label,priority)
      where exists(select from food_diary.record_mission_credits c
        where c.member_id=actor and c.mission=b.code)) || earned,
    'missions',(select jsonb_agg(jsonb_build_object('name',label,'current',progress,'target',target,'rewardXp',coalesce(credit.xp,reward),'version',coalesce(credit.rule_version,version))
      order by target,code) from (
        select code,label,progress,target,reward,starts,version from food_diary.record_missions(actor,today)
        union all select code,label,progress,target,reward,starts,version from food_diary.exploration_missions(actor,today)
        union all select 'daily_verify','오늘 방문 인증',count(*)::integer,1,10,today,1
          from food_diary.record_mission_credits where member_id=actor and period_start=today and mission='daily_verify'
      ) missions left join food_diary.record_mission_credits credit
        on credit.member_id=actor and credit.mission=missions.code and credit.period_start=missions.starts));
end
$$;
revoke all on function public.food_diary_progress() from public,anon;
grant execute on function public.food_diary_progress() to authenticated;
-- receipts
-- Permanent upload IDs prevent replay of a detached receipt. The object itself
-- can be erased as soon as the new attachment transaction commits.
create table if not exists food_diary.receipts (
  member_id uuid not null references food_diary.members,
  id uuid not null,
  visit_id uuid not null references food_diary.visits,
  created_at timestamptz not null default now(),
  retired_at timestamptz,
  erased_at timestamptz,
  primary key(member_id,id)
);
create unique index if not exists one_current_receipt on food_diary.receipts(visit_id) where retired_at is null;
revoke all on food_diary.receipts from public,anon,authenticated;
alter table food_diary.visits add column if not exists expense_version integer not null default 0;

create or replace function public.food_diary_receipt_owner(photo_input uuid)
returns uuid language sql stable security definer set search_path='' as $$
  select r.member_id from food_diary.receipts r join food_diary.visits v on v.id=r.visit_id
    where r.id=photo_input and r.member_id=food_diary.active_uid() and v.member_id=food_diary.active_uid() and r.retired_at is null
$$;

create or replace function public.food_diary_visit(visit_id uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',v.id,'storeId',v.store_id,'storeName',s.name,'storeAddress',s.address,'recordedDate',v.recorded_date,
    'paidKrw',v.paid_krw,'verification',v.verification,'expenseVersion',v.expense_version,'receiptUploadId',r.id)
  from food_diary.visits v join food_diary.stores s on s.id=v.store_id
    left join food_diary.receipts r on r.visit_id=v.id and r.member_id=v.member_id and r.retired_at is null
  where v.id=$1 and v.member_id=food_diary.active_uid()
$$;

create or replace function food_diary.expense_response(target uuid)
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object('visit',public.food_diary_visit(target),'retired',array(
    select 'receipt/'||member_id||'/'||id||'.png' from food_diary.receipts
    where member_id=food_diary.active_uid() and retired_at is not null and erased_at is null
    order by retired_at limit 20))
$$;
revoke all on function food_diary.expense_response(uuid) from public,anon,authenticated;

create or replace function public.food_diary_ack_receipts(ids_input uuid[])
returns void language sql security definer set search_path='' as $$
  update food_diary.receipts set erased_at=now() where member_id=food_diary.active_uid()
    and id=any(ids_input) and retired_at is not null and erased_at is null
$$;
revoke all on function public.food_diary_ack_receipts(uuid[]) from public,anon;
grant execute on function public.food_diary_ack_receipts(uuid[]) to authenticated;

create or replace function public.food_diary_edit_expense(visit_input uuid,version_input integer,
  patch_input jsonb,hash_input text,proof_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  v food_diary.visits;
  previous uuid;
  chosen uuid;
  paid integer;
  signing_key text;

begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if version_input is null or version_input<0 or jsonb_typeof(patch_input) is distinct from 'object'
    or patch_input='{}'::jsonb or (patch_input-'paidKrw'-'receiptUploadId')<>'{}'::jsonb
    then raise sqlstate 'PT400'; end if;
  select * into v from food_diary.visits where id=visit_input and member_id=actor for update;
  if not found then raise sqlstate 'PT404'; end if;
  select id into previous from food_diary.receipts where visit_id=v.id and member_id=actor and retired_at is null;
  chosen:=previous;
  paid:=v.paid_krw;
  if patch_input?'paidKrw' then
    if jsonb_typeof(patch_input->'paidKrw') not in ('number','null') then raise sqlstate 'PT400'; end if;
    paid:=(patch_input->>'paidKrw')::integer;
    if paid<0 then raise sqlstate 'PT400'; end if;
  end if;
  if patch_input?'receiptUploadId' then chosen:=(patch_input->>'receiptUploadId')::uuid; end if;
  -- A lost response can be retried without overwriting an intervening edit.
  if (paid,chosen) is not distinct from (v.paid_krw,previous) then
    return food_diary.expense_response(v.id);
  end if;
  if version_input<>v.expense_version then raise sqlstate 'PT409'; end if;
  if chosen is distinct from previous then
    if previous is not null then
      update food_diary.receipts set retired_at=now() where member_id=actor and id=previous;

    end if;
    if chosen is not null then
      select secret into signing_key from food_diary.photo_signing;
      if signing_key is null or hash_input is null or hash_input !~ '^[0-9a-f]{64}$'
        or proof_input is distinct from encode(extensions.hmac(
          'receipt:'||actor||':'||chosen||':'||hash_input,signing_key,'sha256'),'hex')
        then raise sqlstate 'PT403'; end if;
      insert into food_diary.receipts(member_id,id,visit_id) values(actor,chosen,v.id);
    end if;
  end if;
  update food_diary.visits set paid_krw=paid,expense_version=expense_version+1 where id=v.id;
  return food_diary.expense_response(v.id);
exception when unique_violation then raise sqlstate 'PT409';
  when invalid_text_representation or numeric_value_out_of_range then raise sqlstate 'PT400';
end $$;
revoke all on function public.food_diary_receipt_owner(uuid),public.food_diary_edit_expense(uuid,integer,jsonb,text,text)
  from public,anon;
grant execute on function public.food_diary_receipt_owner(uuid),public.food_diary_edit_expense(uuid,integer,jsonb,text,text)
  to authenticated;
-- store-history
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
-- location-review
-- Only independently verified store coordinates are stored here.
create table if not exists food_diary.location_history (
  store_id uuid not null references food_diary.stores,
  version integer not null check(version>0),
  region_id uuid not null references food_diary.regions,
  latitude double precision not null check(latitude between -90 and 90),
  longitude double precision not null check(longitude between -180 and 180),
  reviewer uuid not null references food_diary.members,
  reason text not null check(length(trim(reason)) between 1 and 500),
  reviewed_at timestamptz not null default now(),
  primary key(store_id,version)
);
revoke all on food_diary.location_history from public,anon,authenticated;

create or replace function public.food_diary_location(store_input uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role in ('moderator','auditor'))
    then raise sqlstate 'PT403'; end if;
  return (select jsonb_build_object('latitude',l.latitude,'longitude',l.longitude,
      'province',p.name,'district',d.name,'town',n.name,'version',coalesce(h.version,0),
      'reviewedAt',h.reviewed_at,'reason',h.reason)
    from food_diary.stores s left join food_diary.store_locations l on l.store_id=s.id
    left join food_diary.regions n on n.id=s.region_id and n.depth=3
    left join food_diary.regions d on d.id=n.parent_id left join food_diary.regions p on p.id=d.parent_id
    left join lateral (select * from food_diary.location_history where store_id=s.id order by version desc limit 1) h on true
    where s.id=store_input and s.state='active');
end $$;

create or replace function public.food_diary_set_location(store_input uuid,version_input integer,
  lat_input double precision,lon_input double precision,province_input text,district_input text,town_input text,reason_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  prior jsonb;
  names text[]:=array[trim(province_input),trim(district_input),trim(town_input)];
  parent uuid;
  child uuid;
begin
  perform 1 from food_diary.staff where member_id=actor and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if lat_input is null or lon_input is null or lat_input not between -90 and 90 or lon_input not between -180 and 180
    or version_input is null or version_input<0 or coalesce(length(trim(reason_input)),0) not between 1 and 500
    or exists(select from unnest(names) x where coalesce(length(x),0) not between 1 and 80 or x ~ '[[:cntrl:]]')
    then raise sqlstate 'PT400'; end if;
  perform 1 from food_diary.stores where id=store_input and state='active' for update;
  if not found then raise sqlstate 'PT404'; end if;
  prior:=public.food_diary_location(store_input);
  if (prior->>'version')::int<>version_input then
    if (prior->>'version')::int=version_input+1 and exists(select from food_diary.location_history h
      where h.store_id=store_input and h.version=version_input+1 and h.reviewer=actor
      and h.latitude=lat_input and h.longitude=lon_input and h.reason=trim(reason_input))
      and array[prior->>'province',prior->>'district',prior->>'town']=names then return prior; end if;
    raise sqlstate 'PT409';
  end if;
  for i in 1..3 loop
    insert into food_diary.regions(name,depth,parent_id) values(names[i],i,parent)
      on conflict(parent_id,name) do nothing;
    select id into strict child from food_diary.regions where parent_id is not distinct from parent and name=names[i];
    parent:=child;
  end loop;
  insert into food_diary.store_locations(store_id,latitude,longitude) values(store_input,lat_input,lon_input)
    on conflict(store_id) do update set latitude=excluded.latitude,longitude=excluded.longitude;
  update food_diary.stores set region_id=child where id=store_input;
  insert into food_diary.location_history(store_id,version,region_id,latitude,longitude,reviewer,reason)
    values(store_input,version_input+1,child,lat_input,lon_input,actor,trim(reason_input));
  return public.food_diary_location(store_input);
end $$;

-- Present only the validation results and approximate interval, not a private
-- review, member identity, receipt, capture token, actual time or coordinates.
create or replace function public.food_diary_revisit_queue()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role='moderator')
    then raise sqlstate 'PT403'; end if;
  return jsonb_build_object('items',coalesce((select jsonb_agg(jsonb_build_object(
    'visitId',q.id,'storeName',q.name,'address',q.address,'minutesApart',q.minutes,
    'eligible',q.eligible) order by q.issued_at,q.id) from (
      select v.id,s.name,s.address,c.issued_at,
        (select floor(min(abs(extract(epoch from other.issued_at-c.issued_at)))/60)::int
          from food_diary.captures other join food_diary.visits ov on ov.id=other.visit_id
          where other.member_id=v.member_id and other.outcome='verified' and ov.id<>v.id
            and food_diary.store_identity(ov.store_id)=food_diary.store_identity(v.store_id)) minutes,
        (r.deleted_at is null and r.hidden_at is null and not exists(select from food_diary.sanctions x
          where x.visit_id=v.id and x.kind='revoke_xp' and x.overturned_at is null)) eligible
      from food_diary.visits v join food_diary.captures c on c.visit_id=v.id and c.outcome='pending'
      join food_diary.reviews r on r.food_asset_id=c.photo_id join food_diary.stores s on s.id=v.store_id
      where v.verification='pending' and v.member_id<>food_diary.active_uid()
      order by c.issued_at,v.id limit 20
    ) q),'[]'::jsonb));
end $$;
revoke all on function public.food_diary_revisit_queue(),public.food_diary_location(uuid),
 public.food_diary_set_location(uuid,integer,double precision,double precision,text,text,text,text) from public,anon;
grant execute on function public.food_diary_revisit_queue(),public.food_diary_location(uuid),
 public.food_diary_set_location(uuid,integer,double precision,double precision,text,text,text,text) to authenticated;
-- store-submissions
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
-- contributions
-- A menu change can pay the author through only one path, regardless of page count.
create table if not exists food_diary.contribution_credits (
  member_id uuid not null references food_diary.members,
  event_id uuid not null,
  kind text not null,
  day date not null,
  slot integer not null check(slot between 1 and 5),
  xp integer not null check(xp>0),
  rule_version integer not null,
  primary key(member_id,event_id),
  unique(member_id,kind,day,slot)
);
revoke all on food_diary.contribution_credits from public,anon,authenticated;

create or replace function food_diary.credit_change(actor uuid,event_input uuid,category text,at_time timestamptz)
returns void language plpgsql set search_path='' as $$
declare
  reward integer;
  cap integer;
  local_day date:=(at_time at time zone 'Asia/Seoul')::date;
begin
  select points,maximum into strict reward,cap from (values
    ('board',20,3),('store',50,2),('correction',20,2),('menu',10,5),('price',10,3),('vote',5,5)
  ) rules(label,points,maximum) where label=category;
  perform from food_diary.members where id=actor for no key update;
  if not found or exists(select from food_diary.withdrawals where member_id=actor) then return; end if;
  insert into food_diary.contribution_credits(member_id,event_id,kind,day,slot,xp,rule_version)
    select actor,event_input,category,local_day,n,reward,1 from generate_series(1,cap) n
    where not exists(select from food_diary.contribution_credits
      where member_id=actor and kind=category and day=local_day and slot=n)
    order by n limit 1 on conflict do nothing;
end $$;

create or replace function food_diary.credit_store_submission()
returns trigger language plpgsql set search_path='' as $$
begin
  perform food_diary.credit_change(new.author,new.id,
    case when new.correction_id is null then 'store' else 'correction' end,new.decided_at);
  return new;
end $$;
drop trigger if exists credit_store_submission on food_diary.store_submissions;
create trigger credit_store_submission after update on food_diary.store_submissions
  for each row when (old.decided_at is null and new.store_id is not null)
  execute function food_diary.credit_store_submission();

create or replace function food_diary.credit_menu_change()
returns trigger language plpgsql set search_path='' as $$
declare
  author uuid;
  category text;
  participant uuid;
begin
  select contributor_id into strict author from food_diary.menu_candidates where id=new.candidate_id;
  if new.approved then
    category:=case when exists(select from food_diary.menu_boards where candidate_id=new.candidate_id)
      then 'board' else new.change_kind end;
  end if;
  -- Lock all recipients in a consistent order before mission processing.
  for participant in
    select voter_id from food_diary.menu_votes where candidate_id=new.candidate_id
      and agrees=new.approved and voter_id<>author and voter_id is distinct from auth.uid()
    union select author order by 1
  loop
    if participant<>author then
      perform food_diary.credit_change(participant,new.candidate_id,'vote',new.reviewed_at);
    elsif category is not null then
      perform food_diary.credit_change(author,new.candidate_id,category,new.reviewed_at);
    else
      perform from food_diary.members where id=author for no key update;
    end if;
  end loop;
  return new;
end $$;
drop trigger if exists credit_change on food_diary.menu_decisions;
create trigger credit_change after insert on food_diary.menu_decisions
  for each row execute function food_diary.credit_menu_change();
revoke all on function food_diary.credit_change(uuid,uuid,text,timestamptz),
  food_diary.credit_menu_change(),food_diary.credit_store_submission() from public,anon,authenticated;
-- naver
-- Empty until an operator sets a verified budget and a separate Worker secret.
create table if not exists food_diary.naver_budget (
  singleton boolean primary key default true check(singleton),
  secret_hash bytea not null check(octet_length(secret_hash)=32),
  daily_limit integer not null check(daily_limit between 0 and 10000),
  usage_day date,
  used integer not null default 0 check(used>=0)
);
revoke all on food_diary.naver_budget from public,anon,authenticated;
create or replace function public.food_diary_reserve_naver(proof text)
returns text language plpgsql security definer set search_path='' as $$
declare
  today date:=(clock_timestamp() at time zone 'Asia/Seoul')::date;
  budget food_diary.naver_budget;
begin
  if proof is null or proof !~ '^[0-9a-f]{64}$' then return 'disabled'; end if;
  select * into budget from food_diary.naver_budget
    where secret_hash=sha256(convert_to(proof,'UTF8')) for update;
  if not found or budget.daily_limit=0 or budget.usage_day>today then return 'disabled'; end if;
  if budget.usage_day=today and budget.used>=budget.daily_limit then return 'limited'; end if;
  update food_diary.naver_budget set usage_day=today,
    used=case when usage_day=today then used+1 else 1 end where singleton;
  return 'reserved';
end $$;
revoke all on function public.food_diary_reserve_naver(text) from public;
grant execute on function public.food_diary_reserve_naver(text) to anon,authenticated;
-- photo-cleanup
-- Reserve hashed object identities before erasure, serializing with attachment.
create table if not exists food_diary.retired_objects (
  fingerprint bytea primary key,
  retired_at timestamptz not null default now()
);
revoke all on food_diary.retired_objects from public,anon,authenticated;

create or replace function food_diary.guard_photo_attachment()
returns trigger language plpgsql security definer set search_path='' as $$
declare
  object_key text;
  owner_id uuid;
begin
  case tg_table_name
    when 'food_assets' then object_key:='food/'||new.member_id||'/'||new.id||'.png';
    when 'receipts' then object_key:='receipt/'||new.member_id||'/'||new.id||'.png';
    when 'store_submissions' then object_key:='store/'||new.author||'/'||new.photo||'.png';
    when 'menu_boards' then
      select contributor_id into strict owner_id from food_diary.menu_candidates where id=new.candidate_id;
      object_key:='menu/'||owner_id||'/'||new.id||'.png';
  end case;
  perform pg_advisory_xact_lock(48733,hashtext(object_key));
  if exists(select from food_diary.retired_objects where fingerprint=sha256(convert_to(object_key,'UTF8')))
    then raise sqlstate 'PT409'; end if;
  return new;
end $$;
revoke all on function food_diary.guard_photo_attachment() from public,anon,authenticated;
create or replace trigger check_food_object before insert on food_diary.food_assets
  for each row execute function food_diary.guard_photo_attachment();
create or replace trigger check_receipt_object before insert on food_diary.receipts
  for each row execute function food_diary.guard_photo_attachment();
create or replace trigger check_store_object before insert on food_diary.store_submissions
  for each row execute function food_diary.guard_photo_attachment();
create or replace trigger check_menu_object before insert on food_diary.menu_boards
  for each row execute function food_diary.guard_photo_attachment();

create or replace function public.food_diary_cleanup_batch(batch_input text,proof_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  secret_key text;
  batch jsonb;
  object_key text;
  owner_id uuid;
  photo_id uuid;
  keep boolean;
  cutoff timestamptz;
  eligible text[]:='{}';
begin
  select secret into secret_key from food_diary.photo_signing;
  if secret_key is null or batch_input is null or length(batch_input)>16000 or proof_input is distinct from
    encode(extensions.hmac('cleanup:v1:'||batch_input,secret_key,'sha256'),'hex')
    then raise sqlstate 'PT403'; end if;
  batch:=batch_input::jsonb;
  if jsonb_typeof(batch->'keys') is distinct from 'array' or jsonb_array_length(batch->'keys')>100
    or coalesce(batch->>'mode','') not in ('preview','erase')
    or coalesce((batch->>'days')::integer,0) not between 1 and 3650
    or abs(extract(epoch from now())-coalesce((batch->>'at')::bigint,0))>300
    then raise sqlstate 'PT400'; end if;
  cutoff:=now()-make_interval(days=>(batch->>'days')::integer);
  for object_key in select distinct value from jsonb_array_elements_text(batch->'keys') order by value loop
    if object_key is null or object_key !~ '^(food|receipt|menu|store)/([0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/)[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}[.]png$'
      then raise sqlstate 'PT400'; end if;
    owner_id:=split_part(object_key,'/',2)::uuid;
    photo_id:=left(split_part(object_key,'/',3),36)::uuid;
    perform pg_advisory_xact_lock(48733,hashtext(object_key));
    case split_part(object_key,'/',1)
      when 'food' then
        select exists(select from food_diary.food_assets f left join food_diary.reviews r on r.food_asset_id=f.id
          where f.id=photo_id and f.member_id=owner_id and (r.deleted_at is null or r.deleted_at>=cutoff)) into keep;
      when 'receipt' then
        select exists(select from food_diary.receipts r where r.id=photo_id and r.member_id=owner_id
          and r.retired_at is null) into keep;
      when 'menu' then
        select exists(select from food_diary.menu_boards b join food_diary.menu_candidates c on c.id=b.candidate_id
          where b.id=photo_id and c.contributor_id=owner_id) into keep;
      when 'store' then
        select exists(select from food_diary.store_submissions s where s.photo=photo_id and s.author=owner_id) into keep;
    end case;
    if not keep then
      if batch->>'mode'='erase' then
        insert into food_diary.retired_objects(fingerprint) values(sha256(convert_to(object_key,'UTF8')))
          on conflict do nothing;
      end if;
      eligible:=array_append(eligible,object_key);
    end if;
  end loop;
  return to_jsonb(eligible);
end $$;
revoke all on function public.food_diary_cleanup_batch(text,text) from public,authenticated;
grant execute on function public.food_diary_cleanup_batch(text,text) to anon;
-- Export only fingerprints from the latest known-good state for isolated recovery.
-- A missing reference is never an instruction to restore a stale backup object.
create or replace view food_diary.recovery_manifest as
  select sha256(convert_to(object_key,'UTF8')) fingerprint, content_hash from (
    select f.storage_key object_key,f.sha256 content_hash from food_diary.food_assets f
      join food_diary.reviews r on r.food_asset_id=f.id where r.deleted_at is null
    union all
    select 'receipt/'||member_id||'/'||id||'.png',null::text from food_diary.receipts where retired_at is null
    union all
    select 'menu/'||c.contributor_id||'/'||b.id||'.png',b.sha256 from food_diary.menu_boards b
      join food_diary.menu_candidates c on c.id=b.candidate_id
    union all
    select 'store/'||author||'/'||photo||'.png',digest from food_diary.store_submissions
  ) assets where not exists(select from food_diary.retired_objects t
    where t.fingerprint=sha256(convert_to(object_key,'UTF8')));
revoke all on food_diary.recovery_manifest from public,anon,authenticated;
-- withdrawal
create table if not exists food_diary.withdrawal_challenges (
  member_id uuid primary key,
  challenge uuid not null default gen_random_uuid(),
  session_hash bytea not null,
  issued_at timestamptz not null default now()
);
revoke all on food_diary.withdrawal_challenges from public,anon,authenticated;

create or replace function public.food_diary_upload_actor()
returns jsonb language sql security definer set search_path='' as $$
  select jsonb_build_object('id',food_diary.active_uid())
$$;

create or replace function public.food_diary_begin_withdrawal()
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  sid text:=nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'session_id';
  token uuid;
begin
  if actor is null or coalesce(sid,'')='' then raise sqlstate 'PT401'; end if;
  insert into food_diary.withdrawal_challenges(member_id,session_hash)
    values(actor,sha256(convert_to(sid,'UTF8')))
    on conflict(member_id) do update set challenge=excluded.challenge,
      session_hash=excluded.session_hash,issued_at=excluded.issued_at
    where withdrawal_challenges.session_hash<>excluded.session_hash
      or withdrawal_challenges.issued_at<now()-interval '5 minutes'
    returning challenge into token;
  if not found then select challenge into token from food_diary.withdrawal_challenges where member_id=actor; end if;
  return jsonb_build_object('challenge',token);
end $$;

create or replace function public.food_diary_withdraw(challenge_input uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid();
  claims jsonb:=nullif(current_setting('request.jwt.claims',true),'')::jsonb;
  sid text:=claims->>'session_id';
  ticket food_diary.withdrawal_challenges;
  result jsonb:='{"status":"processing"}'::jsonb;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  perform pg_advisory_xact_lock(58341,hashtext(actor::text));
  if exists(select from food_diary.withdrawals where member_id=actor) then return result; end if;
  select * into ticket from food_diary.withdrawal_challenges where member_id=actor for update;
  if not found or ticket.challenge is distinct from challenge_input or ticket.issued_at<now()-interval '5 minutes'
    or coalesce(sid,'')='' or ticket.session_hash=sha256(convert_to(sid,'UTF8'))
    or not exists(select from jsonb_array_elements(claims->'amr') a where a->>'method' in ('password','oauth')
      and (a->>'timestamp')::bigint between floor(extract(epoch from ticket.issued_at)) and extract(epoch from now())+30)
    then raise sqlstate 'PT403'; end if;

  insert into food_diary.withdrawals(member_id) values(actor);
  delete from food_diary.withdrawal_challenges where member_id=actor;
  delete from food_diary.staff where member_id=actor;
  update food_diary.members set nickname='탈퇴 회원',profile_completed=false,
    activity_region=null,favorite_food=null,region_id=null where id=actor;
  delete from food_diary.follows where follower=actor or followed=actor;
  delete from food_diary.blocks where blocker=actor or blocked=actor;
  delete from food_diary.likes where member_id=actor or review_id in
    (select id from food_diary.reviews where member_id=actor);
  delete from food_diary.comments where member_id=actor or review_id in
    (select id from food_diary.reviews where member_id=actor);
  update food_diary.reports set reason='탈퇴 회원' where reporter=actor;
  update food_diary.appeals set reason='탈퇴 회원' where member_id=actor;
  delete from food_diary.review_requests where member_id=actor;
  delete from food_diary.captures where member_id=actor;
  delete from food_diary.reviews where member_id=actor;
  delete from food_diary.food_assets where member_id=actor;
  delete from food_diary.receipts where member_id=actor;
  delete from food_diary.menu_votes where voter_id=actor;
  delete from food_diary.menu_boards where candidate_id in
    (select id from food_diary.menu_candidates where contributor_id=actor);
  delete from food_diary.menu_votes where candidate_id in
    (select id from food_diary.menu_candidates c where c.contributor_id=actor
      and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id));
  delete from food_diary.menu_candidates c where contributor_id=actor
    and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id);
  delete from food_diary.store_submissions where author=actor;
  delete from food_diary.contribution_credits where member_id=actor;
  delete from food_diary.record_mission_credits where member_id=actor;
  delete from food_diary.visit_regions where visit_id in (select id from food_diary.visits where member_id=actor);
  delete from food_diary.visit_xp_ledger where visit_id in (select id from food_diary.visits where member_id=actor);
  delete from food_diary.visit_xp_slots where member_id=actor;
  delete from food_diary.visit_xp_days where member_id=actor;
  delete from food_diary.visits v where v.member_id=actor
    and not exists(select from food_diary.sanctions s where s.visit_id=v.id)
    and not exists(select from food_diary.revisit_decisions d where d.visit_id=v.id);
  -- Preserve references required by moderation records while removing private amounts.
  update food_diary.visits set paid_krw=null,request_key=null,created_at=null where member_id=actor;
  return result;
end $$;
revoke all on function public.food_diary_upload_actor(),public.food_diary_begin_withdrawal(),
  public.food_diary_withdraw(uuid) from public,anon;
grant execute on function public.food_diary_upload_actor(),public.food_diary_begin_withdrawal(),
  public.food_diary_withdraw(uuid) to authenticated;
create or replace function public.food_diary_bundle_id()
returns text language sql immutable security invoker set search_path='' as $$select '8189b946b5f263bcf36fae0c4c50ca396d1e91a3d18485fd1931c8f1478537f9'::text$$;
revoke all on function public.food_diary_bundle_id() from public;
grant execute on function public.food_diary_bundle_id() to anon,authenticated;
commit;
