-- Local PostgreSQL proof of concept. Keep this schema outside the public Data API.
create schema food_diary;
revoke all on schema food_diary from public;
set search_path = food_diary, pg_catalog;

create table members (
  id uuid primary key default gen_random_uuid(),
  nickname text not null check (length(trim(nickname)) between 1 and 30)
);

create table stores (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  address text not null,
  origin text not null check (origin in ('user_observed', 'admin_observed', 'licensed_dataset'))
);

create table menus (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references stores,
  name text not null,
  unique (id, store_id)
);

create table visits (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references members,
  store_id uuid not null references stores,
  recorded_date date not null,
  activity_date date not null,
  verification text not null default 'general'
    check (verification in ('general', 'pending', 'verified', 'rejected')),
  paid_krw integer check (paid_krw >= 0),
  unique (id, member_id, store_id),
  unique (id, member_id, activity_date)
);

-- Only validated and finalized food images enter this table.
create table food_assets (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references members,
  storage_key text not null unique,
  sha256 text not null unique check (sha256 ~ '^[0-9a-f]{64}$'),
  unique (id, member_id)
);

create table reviews (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null,
  store_id uuid not null,
  visit_id uuid not null,
  menu_id uuid not null,
  food_asset_id uuid not null unique,
  stars smallint not null check (stars between 1 and 5),
  body text check (length(body) <= 1000),
  tags text[] not null default '{}',
  visibility text not null check (visibility in ('public', 'private')),
  created_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (visit_id, member_id, store_id) references visits (id, member_id, store_id),
  foreign key (menu_id, store_id) references menus (id, store_id),
  foreign key (food_asset_id, member_id) references food_assets (id, member_id)
);
create index review_by_visit on reviews (visit_id) where deleted_at is null;

-- Multiple independent sessions serialize their slot allocation on this row.
create table visit_xp_days (
  member_id uuid not null references members,
  activity_date date not null,
  primary key (member_id, activity_date)
);

create table visit_xp_slots (
  visit_id uuid primary key,
  member_id uuid not null,
  activity_date date not null,
  slot smallint not null check (slot between 1 and 5),
  unique (member_id, activity_date, slot),
  foreign key (visit_id, member_id, activity_date) references visits (id, member_id, activity_date)
);

create table visit_xp_ledger (
  visit_id uuid not null references visit_xp_slots,
  event_type text not null check (event_type in ('base', 'gps_bonus', 'revoked')),
  delta smallint not null,
  check ((event_type = 'base' and delta = 40)
      or (event_type = 'gps_bonus' and delta = 10)
      or (event_type = 'revoked' and delta in (-40, -50))),
  created_at timestamptz not null default now(),
  primary key (visit_id, event_type)
);

-- Call in the same transaction as publish/verification. Review and verification
-- writes must acquire the visit lock first. The caller derives member identity.
create function award_visit_xp(p_visit uuid, p_member uuid)
returns table (granted integer, status text)
language plpgsql set search_path = food_diary, pg_catalog as $$
declare
  target visits%rowtype;
  next_slot integer;
  added integer;
  total integer := 0;
begin
  select * into target from visits where id = p_visit and member_id = p_member for update;
  if not found then
    raise exception 'visit not found' using errcode = 'P0002';
  end if;

  if not exists (select 1 from reviews where visit_id = p_visit and deleted_at is null)
      or target.verification = 'pending'
      or exists (select 1 from visit_xp_ledger where visit_id = p_visit and event_type = 'revoked') then
    return query select 0, 'ineligible'::text;
    return;
  end if;

  if not exists (select 1 from visit_xp_slots where visit_id = p_visit) then
    insert into visit_xp_days values (p_member, target.activity_date) on conflict do nothing;
    perform 1 from visit_xp_days where member_id = p_member and activity_date = target.activity_date for update;
    select count(*) + 1 into next_slot from visit_xp_slots
      where member_id = p_member and activity_date = target.activity_date;

    if next_slot > 5 then
      return query select 0, 'daily_limit'::text;
      return;
    end if;

    insert into visit_xp_slots values (p_visit, p_member, target.activity_date, next_slot);
    insert into visit_xp_ledger (visit_id, event_type, delta) values (p_visit, 'base', 40);
    total := 40;
  end if;

  if target.verification = 'verified' then
    insert into visit_xp_ledger (visit_id, event_type, delta)
      values (p_visit, 'gps_bonus', 10) on conflict do nothing;
    get diagnostics added = row_count;
    total := total + 10 * added;
  end if;

  return query select total, case when total > 0 then 'awarded' else 'already_awarded' end;
end;
$$;
revoke execute on function award_visit_xp(uuid, uuid) from public;

-- Restrict this view to service access and scope by authenticated member.
create view monthly_spend as
select member_id, date_trunc('month', recorded_date::timestamp)::date as month_start,
       count(*) as visits, count(paid_krw) as visits_with_amount,
       sum(paid_krw) as paid_krw
from visits v
where exists (select 1 from reviews r where r.visit_id = v.id and r.deleted_at is null)
group by member_id, date_trunc('month', recorded_date::timestamp)::date;
