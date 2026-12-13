-- Apply after phase2.sql. Independent of the optional GPS pilot.
begin;
create table if not exists food_diary.monthly_budgets(
 member_id uuid references food_diary.members on delete cascade,
 month_key text not null,
 amount integer check(amount between 1 and 999999999),
 version integer not null default 1,
 primary key(member_id,month_key)
);
revoke all on food_diary.monthly_budgets from public,anon,authenticated;
alter table food_diary.monthly_budgets enable row level security;

create or replace function food_diary.clear_budgets() returns trigger language plpgsql security definer set search_path='' as $$
begin
 delete from food_diary.monthly_budgets where member_id=new.member_id;
 return new;
end $$;
revoke all on function food_diary.clear_budgets() from public,anon,authenticated;
create or replace trigger clear_budgets after insert on food_diary.withdrawals
 for each row execute function food_diary.clear_budgets();

create or replace function public.food_diary_set_budget(month_input text,amount_input integer,version_input integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=food_diary.active_uid(); current_version integer; old_amount integer;
begin
 if actor is null then raise sqlstate 'PT401'; end if;
 if month_input is null or month_input !~ '^[1-9][0-9]{3}-(0[1-9]|1[0-2])$' or month_input<'1900-01'
    or month_input>to_char(now() at time zone 'Asia/Seoul','YYYY-MM')
    or version_input is null or version_input not between 0 and 2147483646
    or amount_input not between 1 and 999999999 then raise sqlstate 'PT400'; end if;
 perform from food_diary.members where id=actor for update;
 if food_diary.active_uid() is null then raise sqlstate 'PT401'; end if;
 select version,amount into current_version,old_amount from food_diary.monthly_budgets
 where member_id=actor and month_key=month_input;
 current_version:=coalesce(current_version,0);
 if old_amount is distinct from amount_input then
   if version_input<>current_version then raise sqlstate 'PT409'; end if;
   current_version:=current_version+1;
   -- Keep the revision after clearing a goal so a stale browser cannot restore it.
   insert into food_diary.monthly_budgets(member_id,month_key,amount,version)
   values(actor,month_input,amount_input,current_version)
   on conflict(member_id,month_key) do update set amount=excluded.amount,version=excluded.version;
 end if;
 return jsonb_build_object('amount',amount_input,'version',current_version);
end $$;
revoke all on function public.food_diary_set_budget(text,integer,integer) from public,anon;
grant execute on function public.food_diary_set_budget(text,integer,integer) to authenticated;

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
    select jsonb_build_object('budget',coalesce((
      select jsonb_build_object('amount',b.amount,'version',b.version)
      from food_diary.monthly_budgets b where b.member_id=food_diary.active_uid() and b.month_key=month_input
    ),jsonb_build_object('amount',null,'version',0)), 'items', coalesce(jsonb_agg(jsonb_build_object(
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
commit;
