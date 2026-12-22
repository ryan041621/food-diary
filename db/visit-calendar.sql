begin;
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
commit;
