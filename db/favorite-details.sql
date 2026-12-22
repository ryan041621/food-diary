-- Requires phase2.sql. Existing saved stores remain in place.
begin;
alter table food_diary.saved_stores
 add column if not exists plan text not null default 'saved' check(plan in ('saved','want','again')),
 add column if not exists tags text not null default '' check(length(tags)<=100),
 add column if not exists note text not null default '' check(length(note)<=500),
 add column if not exists revision uuid not null default gen_random_uuid();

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
   -- Older clients must not discard notes on a single star tap.
   perform from food_diary.saved_stores where member_id=actor and store_id=store_input for update;
   if found then
     delete from food_diary.saved_stores where member_id=actor and store_id=store_input
       and plan='saved' and tags='' and note='';
     if not found then raise sqlstate 'PT409'; end if;
   end if;
 end if;
 return (select jsonb_build_object(
    'ids',coalesce(jsonb_agg(f.store_id order by f.added_at,f.store_id),'[]'::jsonb),
    'details',coalesce(jsonb_object_agg(f.store_id,jsonb_build_object(
      'name',s.name,'address',s.address,'active',s.state='active',
      'plan',f.plan,'tags',f.tags,'note',f.note,'revision',f.revision)),'{}'::jsonb))
   from food_diary.saved_stores f join food_diary.stores s on s.id=f.store_id where f.member_id=actor);
end $$;

create or replace function public.food_diary_favorite_details(store_input uuid, revision_input uuid,
 plan_input text, tags_input text, note_input text, remove_input boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=food_diary.active_uid(); old_row food_diary.saved_stores;
begin
 if actor is null then raise sqlstate 'PT401'; end if;
 if store_input is null or revision_input is null or remove_input is null or
    plan_input is null or plan_input not in ('saved','want','again') or
    tags_input is null or length(tags_input)>100 or note_input is null or length(note_input)>500
 then raise sqlstate 'PT400'; end if;
 select * into old_row from food_diary.saved_stores where member_id=actor and store_id=store_input for update;
 if not found then
   if not remove_input then raise sqlstate 'PT409'; end if;
 elsif remove_input then
   if old_row.revision<>revision_input then raise sqlstate 'PT409'; end if;
   delete from food_diary.saved_stores where member_id=actor and store_id=store_input;
 elsif (old_row.plan,old_row.tags,old_row.note) is distinct from (plan_input,tags_input,note_input) then
   if old_row.revision<>revision_input then raise sqlstate 'PT409'; end if;
   update food_diary.saved_stores set plan=plan_input,tags=tags_input,note=note_input,revision=gen_random_uuid()
     where member_id=actor and store_id=store_input;
 end if;
 return public.food_diary_favorites(null,null);
end $$;
revoke all on function public.food_diary_favorite_details(uuid,uuid,text,text,text,boolean),
 public.food_diary_favorites(uuid,boolean) from public,anon;
grant execute on function public.food_diary_favorite_details(uuid,uuid,text,text,text,boolean),
 public.food_diary_favorites(uuid,boolean) to authenticated;
commit;
