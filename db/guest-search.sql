begin;
-- Optional follow-up to rollout.sql. Never grant access to the member RPC.
create or replace function public.food_diary_guest_search(query_input text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if query_input is null or query_input !~ '[^[:space:]]' or length(query_input)>120 then
    raise sqlstate 'PT400';
  end if;
  return (
    select jsonb_build_object('stores',coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'id',s->'id','name',s->'name','address',s->'address','menu',s->'menu','price',s->'price'
    )) order by position),'[]'::jsonb))
    from jsonb_array_elements(public.food_diary_search_stores(query_input)->'stores')
      with ordinality as results(s,position)
  );
end $$;
revoke all on function public.food_diary_guest_search(text) from public,authenticated;
grant execute on function public.food_diary_guest_search(text) to anon;
notify pgrst, 'reload schema';
commit;
