begin;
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
commit;
