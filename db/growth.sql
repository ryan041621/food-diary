begin;
-- Each credit is permanent across retries, review deletion and version changes.
create table if not exists food_diary.record_mission_credits (
  member_id uuid not null references food_diary.members,
  mission text not null,
  period_start date not null,
  rule_version integer not null,
  xp integer not null check(xp > 0),
  created_at timestamptz not null default now(),
  primary key(member_id, mission, period_start)
);
revoke all on food_diary.record_mission_credits from public, anon, authenticated;
create index if not exists review_record_days on food_diary.reviews(member_id,created_at)
  where deleted_at is null;

create or replace function food_diary.record_missions(actor uuid, today date)
returns table(code text, label text, starts date, target integer, reward integer, progress integer, version integer)
language sql stable set search_path = '' as $$
  with rules(code,label,starts,target,reward,version) as (values
    ('daily_record','오늘 음식 기록',today,1,10,1),
    ('weekly_days','이번 주 3일 기록',date_trunc('week',today::timestamp)::date,3,100,1),
    ('monthly_days','이번 달 10일 기록',date_trunc('month',today::timestamp)::date,10,200,1)
  ), days as (
    select distinct (created_at at time zone 'Asia/Seoul')::date as day
    from food_diary.reviews where member_id = actor and deleted_at is null
      and created_at >= ((select min(starts) from rules)::timestamp at time zone 'Asia/Seoul')
      and created_at < ((today+1)::timestamp at time zone 'Asia/Seoul')
  )
  select r.code,r.label,r.starts,r.target,r.reward,
    case when c.member_id is not null then r.target
      else least(r.target,(select count(*)::integer from days where day >= r.starts)) end,
    r.version
  from rules r left join food_diary.record_mission_credits c on
    c.member_id = actor and c.mission = r.code and c.period_start = r.starts
  order by r.target
$$;

create or replace function food_diary.credit_record_missions(actor uuid, today date)
returns integer language plpgsql set search_path = '' as $$
declare
  credited integer;
begin
  perform 1 from food_diary.members where id = actor for no key update;
  with awarded as (
    insert into food_diary.record_mission_credits(member_id,mission,period_start,rule_version,xp)
      select actor,code,starts,version,reward
      from food_diary.record_missions(actor,today)
      where progress >= target on conflict do nothing returning xp
  ) select coalesce(sum(xp),0) into credited from awarded;
  return credited;
end
$$;

create or replace function food_diary.level_for_xp(total bigint)
returns integer language sql immutable set search_path = '' as $$
  select max(n+1) from generate_series(0,99) n
  where ceil(50*n*n + 0.5*n*n*n) <= greatest(0,total)
$$;
revoke all on function food_diary.level_for_xp(bigint),food_diary.record_missions(uuid,date),
  food_diary.credit_record_missions(uuid,date) from public,anon,authenticated;

create or replace function public.food_diary_progress()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  today date := (now() at time zone 'Asia/Seoul')::date;
  total bigint;
  lvl integer;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  select greatest(0,
    coalesce((select sum(l.delta) from food_diary.visit_xp_slots s
      join food_diary.visit_xp_ledger l on l.visit_id = s.visit_id where s.member_id = actor
        and not exists(select from food_diary.sanctions x where x.visit_id=s.visit_id and x.kind='revoke_xp' and x.overturned_at is null)),0)
    + coalesce((select sum(xp) from food_diary.record_mission_credits where member_id = actor),0))
    into total;
  lvl := food_diary.level_for_xp(total);
  return jsonb_build_object('xp',total,'level',lvl,
    'nextLevelXp',case when lvl < 100 then ceil(50*lvl*lvl+0.5*lvl*lvl*lvl)::integer end,
    'weeklyRank',food_diary.weekly_rank(actor,today),
    'todaySlotsUsed',(select count(*) from food_diary.visit_xp_slots where member_id=actor and activity_date=today),
    'title',(select case max(case mission when 'monthly_days' then 2 when 'weekly_days' then 1 end)
      when 2 then '한 달의 기록가' when 1 then '꾸준한 기록가' end
      from food_diary.record_mission_credits where member_id=actor and rule_version=1),
    'badges',(select coalesce(jsonb_agg(b.label order by b.priority),'[]'::jsonb)
      from (values ('daily_record','첫 음식 기록',1),('weekly_days','한 주 3일',2),
        ('monthly_days','한 달 10일',3)) b(code,label,priority)
      where exists(select from food_diary.record_mission_credits c
        where c.member_id=actor and c.mission=b.code and c.rule_version=1)),
    'missions',(select jsonb_agg(jsonb_build_object('name',label,'current',progress,'target',target,'rewardXp',reward)
      order by target,code) from (
        select code,label,progress,target,reward from food_diary.record_missions(actor,today)
        union all select 'daily_verify','오늘 방문 인증',count(*)::integer,1,10
          from food_diary.record_mission_credits where member_id=actor and period_start=today and mission='daily_verify'
      ) missions));
end
$$;
revoke all on function public.food_diary_progress() from public,anon;
grant execute on function public.food_diary_progress() to authenticated;
commit;
