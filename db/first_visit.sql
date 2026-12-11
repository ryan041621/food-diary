-- Apply after core.sql. Binary data here is the local R2 stand-in.
set search_path = food_diary, pg_catalog;

create table food_uploads (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references members,
  content_type text not null check (content_type in ('image/jpeg', 'image/png', 'image/webp')),
  byte_length integer not null check (byte_length between 1 and 10485760),
  expires_at timestamptz not null,
  staged_bytes bytea,
  final_bytes bytea,
  asset_id uuid unique,
  consumed_at timestamptz,
  foreign key (asset_id, member_id) references food_assets (id, member_id),
  check ((asset_id is null) = (final_bytes is null)),
  check (asset_id is null or staged_bytes is null)
);

create index visit_by_member_and_date on visits (member_id, recorded_date);

create table request_replays (
  member_id uuid not null references members,
  path text not null,
  key text not null,
  fingerprint text not null,
  response jsonb,
  primary key (member_id, path, key)
);
