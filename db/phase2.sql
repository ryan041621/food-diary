-- Run after rollout.sql and guest-search.sql. Safe to reapply.
begin;
alter table food_diary.visits add column if not exists private_note text check(length(private_note)<=500);
create table if not exists food_diary.saved_stores(
 member_id uuid references food_diary.members,store_id uuid references food_diary.stores,
 added_at timestamptz not null default clock_timestamp(),primary key(member_id,store_id));
create table if not exists food_diary.deleted_keys(
 member_id uuid references food_diary.members, request_key text,primary key(member_id,request_key));
revoke all on food_diary.saved_stores,food_diary.deleted_keys from public,anon,authenticated;

create or replace function food_diary.clear_diary() returns trigger language plpgsql set search_path='' as $$
begin
 delete from food_diary.saved_stores where member_id=new.member_id;
 delete from food_diary.deleted_keys where member_id=new.member_id;
 update food_diary.visits set private_note=null where member_id=new.member_id;
 return new;
end $$;
create or replace trigger clear_diary after insert on food_diary.withdrawals
 for each row execute function food_diary.clear_diary();

create or replace function food_diary.prevent_replay() returns trigger language plpgsql set search_path='' as $$
begin
 if exists(select from food_diary.deleted_keys where member_id=new.member_id and request_key=new.request_key)
 then raise sqlstate 'PT409'; end if;
 return new;
end $$;
create or replace trigger prevent_replay after insert on food_diary.visits
 for each row execute function food_diary.prevent_replay();

create or replace function public.food_diary_favorites(store_input uuid, saved_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=food_diary.active_uid();
begin
 if actor is null then raise sqlstate 'PT401'; end if;
 if (store_input is null)<>(saved_input is null) then raise sqlstate 'PT400'; end if;
 if saved_input then
   perform from food_diary.stores where id=store_input and state='active' for share;
   if not found then raise sqlstate 'PT410'; end if;
   insert into food_diary.saved_stores(member_id,store_id) values(actor,store_input) on conflict do nothing;
 elsif not saved_input then
   delete from food_diary.saved_stores where member_id=actor and store_id=store_input;
 end if;
 return jsonb_build_object('ids',array(select store_id from food_diary.saved_stores where member_id=actor order by added_at,store_id));
end $$;

create or replace function food_diary.unlinked(target uuid) returns boolean language sql stable set search_path='' as $$
 select not exists(select from food_diary.reviews where visit_id=target)
 and not exists(select from food_diary.captures where visit_id=target)
 and not exists(select from food_diary.receipts where visit_id=target)
 and not exists(select from food_diary.visit_xp_slots where visit_id=target)
$$;
create or replace function public.food_diary_visit(visit_id uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',v.id,'storeId',v.store_id,'storeName',s.name,'storeAddress',s.address,'recordedDate',v.recorded_date,
    'paidKrw',v.paid_krw,'verification',v.verification,'expenseVersion',v.expense_version,'receiptUploadId',r.id,
    'privateNote',v.private_note,'canMove',v.verification='general' and food_diary.unlinked(v.id))
  from food_diary.visits v join food_diary.stores s on s.id=v.store_id
    left join food_diary.receipts r on r.visit_id=v.id and r.member_id=v.member_id and r.retired_at is null
  where v.id=$1 and v.member_id=food_diary.active_uid()
$$;

create or replace function public.food_diary_change_visit(visit_input uuid,version_input integer,
 store_input uuid,date_input date,note_input text,remove_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=food_diary.active_uid(); v food_diary.visits;
begin
 if actor is null then raise sqlstate 'PT401'; end if;
 select * into v from food_diary.visits where member_id=actor and id=visit_input for update;
 if not found then raise sqlstate 'PT404'; end if;
 if version_input is distinct from v.expense_version then raise sqlstate 'PT409'; end if;
 if remove_input is null or (not remove_input and (store_input is null or date_input is null
    or (date_input<>v.recorded_date and date_input not between date '1900-01-01' and (now() at time zone 'Asia/Seoul')::date)
    or length(note_input)>500)) then raise sqlstate 'PT400'; end if;
 if remove_input or store_input<>v.store_id then
   if v.verification<>'general' or not food_diary.unlinked(v.id) then raise sqlstate 'PT423'; end if;
   delete from food_diary.visit_regions where visit_id=v.id;
   if remove_input then
     if v.request_key is not null then insert into food_diary.deleted_keys values(actor,v.request_key); end if;
     delete from food_diary.visits where id=v.id;
     return jsonb_build_object('deleted',true);
   end if;
   perform from food_diary.stores where id=store_input and state='active' for share;
   if not found then raise sqlstate 'PT410'; end if;
 end if;
 update food_diary.visits set store_id=store_input, recorded_date=date_input,
 private_note=nullif(trim(note_input),''),expense_version=expense_version+1 where id=v.id;
 return public.food_diary_visit(v.id);
exception when foreign_key_violation then raise sqlstate 'PT423';
end $$;
create or replace trigger moved_region after update of store_id on food_diary.visits
 for each row when (old.store_id<>new.store_id) execute function food_diary.snapshot_region();
revoke all on function food_diary.clear_diary(),food_diary.prevent_replay(),food_diary.unlinked(uuid) from public,anon,authenticated;
revoke all on function public.food_diary_favorites(uuid,boolean),public.food_diary_change_visit(uuid,integer,uuid,date,text,boolean) from public,anon;
grant execute on function public.food_diary_favorites(uuid,boolean),public.food_diary_change_visit(uuid,integer,uuid,date,text,boolean) to authenticated;
commit;
