begin;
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
commit;
