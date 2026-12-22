begin;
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
commit;
