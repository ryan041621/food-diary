begin;
-- Empty until an operator sets a verified budget and a separate Worker secret.
create table if not exists food_diary.naver_budget (
  singleton boolean primary key default true check(singleton),
  secret_hash bytea not null check(octet_length(secret_hash)=32),
  daily_limit integer not null check(daily_limit between 0 and 10000),
  usage_day date,
  used integer not null default 0 check(used>=0)
);
revoke all on food_diary.naver_budget from public,anon,authenticated;
create or replace function public.food_diary_reserve_naver(proof text)
returns text language plpgsql security definer set search_path='' as $$
declare
  today date:=(clock_timestamp() at time zone 'Asia/Seoul')::date;
  budget food_diary.naver_budget;
begin
  if proof is null or proof !~ '^[0-9a-f]{64}$' then return 'disabled'; end if;
  select * into budget from food_diary.naver_budget
    where secret_hash=sha256(convert_to(proof,'UTF8')) for update;
  if not found or budget.daily_limit=0 or budget.usage_day>today then return 'disabled'; end if;
  if budget.usage_day=today and budget.used>=budget.daily_limit then return 'limited'; end if;
  update food_diary.naver_budget set usage_day=today,
    used=case when usage_day=today then used+1 else 1 end where singleton;
  return 'reserved';
end $$;
revoke all on function public.food_diary_reserve_naver(text) from public;
grant execute on function public.food_diary_reserve_naver(text) to anon,authenticated;
commit;
