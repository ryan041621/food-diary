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

-- Rules v1. One visit contributes on its first review day, even if later
-- reviews are added in a different period. Multiple visits share a store.
create index if not exists first_review_day on food_diary.reviews(visit_id,created_at);
create or replace function food_diary.exploration_missions(actor uuid,today date)
returns table(code text,label text,starts date,target integer,reward integer,progress integer,version integer)
language sql stable set search_path='' as $$
  with rules(code,label,starts,target,reward,version) as (values
    ('weekly_board','이번 주 새 메뉴판 승인',date_trunc('week',today::timestamp)::date,1,50,1),
    ('weekly_stores','이번 주 식당 3곳 기록',date_trunc('week',today::timestamp)::date,3,50,1),
    ('monthly_stores','이번 달 식당 10곳 기록',date_trunc('month',today::timestamp)::date,10,300,1),
    ('monthly_contributions','이번 달 서로 다른 메뉴 10개 승인',date_trunc('month',today::timestamp)::date,10,300,1)
  ), places as (
    select distinct food_diary.store_identity(r.store_id) as store_id,(r.created_at at time zone 'Asia/Seoul')::date as day
    from food_diary.reviews r where r.member_id=actor
      and r.created_at >= ((select min(starts) from rules)::timestamp at time zone 'Asia/Seoul')
      and r.created_at < ((today+1)::timestamp at time zone 'Asia/Seoul')
      and not exists(select from food_diary.reviews prev where prev.visit_id=r.visit_id and prev.created_at<r.created_at)
      and exists(select from food_diary.reviews live where live.visit_id=r.visit_id
        and live.deleted_at is null and live.hidden_at is null
        and live.created_at < ((today+1)::timestamp at time zone 'Asia/Seoul'))
  )
  select x.code,x.label,x.starts,x.target,x.reward,
    case when c.member_id is not null then x.target
      when x.code='weekly_board' then (exists(
        select from food_diary.menu_decisions d join food_diary.menu_candidates m on m.id=d.candidate_id
          join food_diary.menu_boards b on b.candidate_id=m.id
        where m.contributor_id=actor and d.approved
          and d.reviewed_at >= (x.starts::timestamp at time zone 'Asia/Seoul')
          and d.reviewed_at < ((today+1)::timestamp at time zone 'Asia/Seoul')))::integer
      when x.code='monthly_contributions' then least(x.target,(
        select count(distinct d.menu_id)::integer from food_diary.menu_decisions d
        join food_diary.menu_candidates m on m.id=d.candidate_id
        where m.contributor_id=actor and d.approved
          and d.reviewed_at >= (x.starts::timestamp at time zone 'Asia/Seoul')
          and d.reviewed_at < ((today+1)::timestamp at time zone 'Asia/Seoul')))
      else least(x.target,(select count(distinct store_id)::integer from places where day>=x.starts))
    end,x.version
  from rules x left join food_diary.record_mission_credits c on
    c.member_id=actor and c.mission=x.code and c.period_start=x.starts
$$;

-- An approval may happen after the contributor left the app.
create or replace function food_diary.credit_contributor()
returns trigger language plpgsql set search_path='' as $$
declare
  actor uuid;
  day date := (new.reviewed_at at time zone 'Asia/Seoul')::date;
begin
  select m.id into actor from food_diary.members m join food_diary.menu_candidates c
    on c.contributor_id=m.id where c.id=new.candidate_id for no key update of m;
  if found then
    insert into food_diary.record_mission_credits(member_id,mission,period_start,rule_version,xp)
      select actor,code,starts,version,reward from food_diary.exploration_missions(actor,day)
      where code in ('monthly_contributions','weekly_board') and progress>=target on conflict do nothing;
  end if;
  return new;
end $$;
drop trigger if exists credit_contributor on food_diary.menu_decisions;
create trigger credit_contributor after insert on food_diary.menu_decisions
  for each row when (new.approved) execute function food_diary.credit_contributor();

-- Operators can group synonymous menu names under a single specialty.
alter table food_diary.menus add column if not exists specialty text
  check(length(trim(specialty)) between 1 and 40);
create or replace function food_diary.specialties(actor uuid)
returns table(field text,places integer,target integer,version integer)
language sql stable set search_path='' as $$
  select lower(trim(coalesce(m.specialty,m.name))),count(distinct food_diary.store_identity(v.store_id))::integer,3,1
  from food_diary.visits v join food_diary.reviews r on r.visit_id=v.id
  join food_diary.menus m on m.id=r.menu_id
  where v.member_id=actor and v.verification='verified' and r.deleted_at is null and r.hidden_at is null
    and not exists(select from food_diary.excluded_visit_xp s where s.visit_id=v.id)
    and not exists(select from food_diary.visit_xp_ledger l where l.visit_id=v.id and l.event_type='revoked')
  group by 1
$$;
revoke all on function food_diary.exploration_missions(uuid,date),food_diary.specialties(uuid),
  food_diary.credit_contributor() from public,anon,authenticated;

create or replace function food_diary.credit_record_missions(actor uuid, today date)
returns integer language plpgsql set search_path = '' as $$
declare
  credited integer;
begin
  perform 1 from food_diary.members where id = actor for no key update;
  with awarded as (
    insert into food_diary.record_mission_credits(member_id,mission,period_start,rule_version,xp)
      select actor,code,starts,version,reward
      from (
        select * from food_diary.record_missions(actor,today)
        union all select * from food_diary.exploration_missions(actor,today)
      ) rules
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
  actor uuid := food_diary.active_uid();
  today date := (now() at time zone 'Asia/Seoul')::date;
  total bigint;
  contributions bigint;
  lvl integer;
  specialties jsonb;
  featured text;
  earned jsonb;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  select coalesce(sum(xp),0) into contributions from food_diary.contribution_credits where member_id=actor;
  select greatest(0,contributions +
    coalesce((select sum(l.delta) from food_diary.visit_xp_slots s
      join food_diary.visit_xp_ledger l on l.visit_id = s.visit_id where s.member_id = actor
        and not exists(select from food_diary.excluded_visit_xp x where x.visit_id=s.visit_id)),0)
    + coalesce((select sum(xp) from food_diary.record_mission_credits where member_id = actor),0))
    into total;
  lvl := food_diary.level_for_xp(total);
  select coalesce(jsonb_agg(jsonb_build_object('name',field,'current',places,'target',target,'version',version)
      order by places desc,field),'[]'::jsonb),
    (array_agg(field||' 전문가' order by places desc,field) filter(where places>=target))[1],
    coalesce(jsonb_agg(field||' 전문가' order by places desc,field) filter(where places>=target),'[]'::jsonb)
    into specialties,featured,earned from food_diary.specialties(actor);
  return jsonb_build_object('xp',total,'contributionXp',contributions,'level',lvl,
    'nextLevelXp',case when lvl < 100 then ceil(50*lvl*lvl+0.5*lvl*lvl*lvl)::integer end,
    'weeklyRank',food_diary.weekly_rank(actor,today),
    'heldXp',(select coalesce(sum(l.delta),0) from food_diary.active_xp_holds h
      join food_diary.visit_xp_ledger l on l.visit_id=h.visit_id where h.member_id=actor
      and not exists(select from food_diary.sanctions x where x.visit_id=h.visit_id
        and x.kind='revoke_xp' and x.overturned_at is null)),
    'todaySlotsUsed',(select count(*) from food_diary.visit_xp_slots where member_id=actor and activity_date=today),
    'specialties',specialties,
    'title',coalesce(featured,(select case max(case mission when 'monthly_days' then 2 when 'weekly_days' then 1 end)
      when 2 then '한 달의 기록가' when 1 then '꾸준한 기록가' end
      from food_diary.record_mission_credits where member_id=actor)),
    'badges',(select coalesce(jsonb_agg(b.label order by b.priority),'[]'::jsonb)
      from (values ('daily_record','첫 음식 기록',1),('weekly_days','한 주 3일',2),
        ('monthly_days','한 달 10일',3),('weekly_stores','한 주 식당 3곳',4),
        ('monthly_stores','한 달 식당 10곳',5),('monthly_contributions','메뉴 기여자',6),('weekly_board','메뉴판 기여자',7)) b(code,label,priority)
      where exists(select from food_diary.record_mission_credits c
        where c.member_id=actor and c.mission=b.code)) || earned,
    'missions',(select jsonb_agg(jsonb_build_object('name',label,'current',progress,'target',target,'rewardXp',coalesce(credit.xp,reward),'version',coalesce(credit.rule_version,version))
      order by target,code) from (
        select code,label,progress,target,reward,starts,version from food_diary.record_missions(actor,today)
        union all select code,label,progress,target,reward,starts,version from food_diary.exploration_missions(actor,today)
        union all select 'daily_verify','오늘 방문 인증',count(*)::integer,1,10,today,1
          from food_diary.record_mission_credits where member_id=actor and period_start=today and mission='daily_verify'
      ) missions left join food_diary.record_mission_credits credit
        on credit.member_id=actor and credit.mission=missions.code and credit.period_start=missions.starts));
end
$$;
revoke all on function public.food_diary_progress() from public,anon;
grant execute on function public.food_diary_progress() to authenticated;
commit;
