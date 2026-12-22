begin;
alter table food_diary.admin_audit drop constraint if exists admin_audit_action_check;
alter table food_diary.admin_audit add constraint admin_audit_action_check
  check(action in ('dismiss','hide','restore','warn','restrict','revoke_xp','hold_xp','release_xp','accept','reject'));

create table if not exists food_diary.sanctions (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null unique references food_diary.reports,
  member_id uuid not null references food_diary.members,
  kind text not null check(kind in ('warn','restrict','revoke_xp')),
  reason text not null,
  created_at timestamptz not null default now(),
  days integer check(days between 1 and 365),
  expires_at timestamptz,
  visit_id uuid references food_diary.visits,
  xp integer,
  overturned_at timestamptz,
  check((kind='restrict')=(days is not null and expires_at is not null)),
  check((kind='revoke_xp')=(visit_id is not null and xp is not null))
);
create unique index if not exists one_active_reversal on food_diary.sanctions(visit_id)
  where kind='revoke_xp' and overturned_at is null;
create index if not exists member_sanctions on food_diary.sanctions(member_id,created_at desc);
create table if not exists food_diary.appeals (
  id uuid primary key default gen_random_uuid(),
  sanction_id uuid not null unique references food_diary.sanctions,
  member_id uuid not null references food_diary.members,
  reason text not null,
  request_key text not null,
  created_at timestamptz not null default now(),
  decision text check(decision in ('accept','reject')),
  decision_reason text,
  decided_at timestamptz,
  unique(member_id,request_key)
);
revoke all on food_diary.sanctions,food_diary.appeals from public,anon,authenticated;

-- The last decision on an open report determines whether XP is held.
-- Closing the report releases its hold in the same transaction.
create or replace view food_diary.active_xp_holds as
  select r.id report_id,v.visit_id,v.member_id
  from food_diary.reports r join food_diary.admin_audit a on a.report_id=r.id and a.version=r.version
  join food_diary.reviews v on v.id=r.entity_id
  where r.status='pending' and r.entity_type='review' and a.action='hold_xp';
revoke all on food_diary.active_xp_holds from public,anon,authenticated;

create or replace view food_diary.excluded_visit_xp as
  select visit_id from food_diary.active_xp_holds
  union all select visit_id from food_diary.sanctions where kind='revoke_xp' and overturned_at is null;
revoke all on food_diary.excluded_visit_xp from public,anon,authenticated;

create or replace function public.food_diary_hold_xp(report_input uuid,action_input text,
  reason_input text,version_input integer,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  ticket food_diary.reports;
  prior food_diary.admin_audit;
  target food_diary.reviews;
begin
  perform 1 from food_diary.staff where member_id=actor and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if action_input is null or action_input not in ('hold_xp','release_xp') or version_input is null
    or version_input<1 or coalesce(length(key_input),0) not between 16 and 128
    or reason_input is null or reason_input !~ '[^[:space:]]' or length(reason_input)>1000
    then raise sqlstate 'PT400'; end if;
  select * into ticket from food_diary.reports where id=report_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  select * into prior from food_diary.admin_audit where admin_audit.actor=food_diary.active_uid() and request_key=key_input;
  if found then
    if (prior.report_id,prior.version,prior.action,prior.reason) is distinct from
      (report_input,version_input+1,action_input,trim(reason_input)) then raise sqlstate 'PT409'; end if;
    return jsonb_build_object('id',ticket.id,'status','pending','version',prior.version);
  end if;
  if ticket.entity_type<>'review' then raise sqlstate 'PT400'; end if;
  if ticket.status<>'pending' or ticket.version<>version_input then raise sqlstate 'PT409'; end if;
  select * into target from food_diary.reviews where id=ticket.entity_id;
  if not found then raise sqlstate 'PT404'; end if;
  if target.member_id=actor then raise sqlstate 'PT403'; end if;
  perform 1 from food_diary.visits where id=target.visit_id for update;
  if action_input='hold_xp' then
    if target.deleted_at is not null or target.hidden_at is not null or target.visibility<>'public'
      or exists(select from food_diary.excluded_visit_xp where visit_id=target.visit_id)
      or (select coalesce(sum(delta),0) from food_diary.visit_xp_ledger where visit_id=target.visit_id)<=0
      then raise sqlstate 'PT409'; end if;
  elsif not exists(select from food_diary.active_xp_holds where report_id=ticket.id) then
    raise sqlstate 'PT409';
  end if;
  update food_diary.reports set version=version+1 where id=ticket.id;
  insert into food_diary.admin_audit(report_id,version,actor,action,reason,request_key)
    values(ticket.id,ticket.version+1,actor,action_input,trim(reason_input),key_input);
  return jsonb_build_object('id',ticket.id,'status','pending','version',ticket.version+1);
exception when unique_violation then raise sqlstate 'PT409';
end $$;
revoke all on function public.food_diary_hold_xp(uuid,text,text,integer,text) from public,anon;
grant execute on function public.food_diary_hold_xp(uuid,text,text,integer,text) to authenticated;

-- Enforce restrictions even when a client uses the Supabase RPC directly.
create or replace function food_diary.guard_community_write()
returns trigger language plpgsql security definer set search_path='' as $$
declare actor uuid;
begin
  if tg_table_name='reviews' then
    if new.visibility<>'public' then return new; end if;
    if tg_op='UPDATE' and old.visibility='public' then return new; end if;
    actor:=new.member_id;
  elsif tg_table_name='follows' then actor:=new.follower;
  else actor:=new.member_id;
  end if;
  if exists(select from food_diary.sanctions where member_id=actor and kind='restrict'
    and overturned_at is null and expires_at>now()) then raise sqlstate 'PT423'; end if;
  return new;
end
$$;
revoke all on function food_diary.guard_community_write() from public,anon,authenticated;
create or replace trigger guard_publications before insert or update of visibility on food_diary.reviews
  for each row execute function food_diary.guard_community_write();
create or replace trigger guard_comments before insert on food_diary.comments
  for each row execute function food_diary.guard_community_write();
create or replace trigger guard_likes before insert on food_diary.likes
  for each row execute function food_diary.guard_community_write();
create or replace trigger guard_follows before insert on food_diary.follows
  for each row execute function food_diary.guard_community_write();

create or replace function public.food_diary_sanction(report_input uuid,action_input text,reason_input text,
  version_input integer,key_input text,days_input integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  ticket food_diary.reports;
  prior food_diary.admin_audit;
  target uuid;
  visit uuid;
  amount integer;
begin
  perform 1 from food_diary.staff where member_id=food_diary.active_uid() and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if action_input is null or action_input not in ('warn','restrict','revoke_xp')
    or reason_input is null or reason_input !~ '[^[:space:]]' or length(reason_input)>1000
    or key_input is null or length(key_input) not between 16 and 128 or version_input is null
    or (action_input='restrict')<>(days_input is not null) or days_input not between 1 and 365
    then raise sqlstate 'PT400'; end if;
  select * into ticket from food_diary.reports where id=report_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  select * into prior from food_diary.admin_audit where actor=food_diary.active_uid() and request_key=key_input;
  if found then
    if prior.report_id<>report_input or prior.version<>version_input+1 or prior.action<>action_input
      or prior.reason<>trim(reason_input) or days_input is distinct from
        (select days from food_diary.sanctions where report_id=report_input)
      then raise sqlstate 'PT409'; end if;
    return jsonb_build_object('id',report_input,'status','closed','version',prior.version);
  end if;
  if ticket.status<>'pending' or ticket.version<>version_input then raise sqlstate 'PT409'; end if;
  case ticket.entity_type
    when 'review' then select member_id,visit_id into target,visit from food_diary.reviews where id=ticket.entity_id;
    when 'comment' then select member_id into target from food_diary.comments where id=ticket.entity_id;
    when 'member' then target:=ticket.entity_id;
    else raise sqlstate 'PT400';
  end case;
  if target is null or target=food_diary.active_uid() then raise sqlstate 'PT403'; end if;
  if action_input='revoke_xp' then
    if visit is null then raise sqlstate 'PT400'; end if;
    perform 1 from food_diary.visits where id=visit and member_id=target for update;
    select sum(delta) into amount from food_diary.visit_xp_ledger where visit_id=visit;
    if coalesce(amount,0)<=0 then raise sqlstate 'PT409'; end if;
  end if;
  insert into food_diary.sanctions(report_id,member_id,kind,reason,days,expires_at,visit_id,xp)
    values(report_input,target,action_input,trim(reason_input),days_input,now()+days_input*interval '24 hours',
      case when action_input='revoke_xp' then visit end,amount);
  update food_diary.reports set status='closed',version=version+1 where id=report_input;
  insert into food_diary.admin_audit(report_id,version,actor,action,reason,request_key)
    values(report_input,version_input+1,food_diary.active_uid(),action_input,trim(reason_input),key_input);
  return jsonb_build_object('id',report_input,'status','closed','version',version_input+1);
exception when unique_violation then raise sqlstate 'PT409';
end
$$;

create or replace function public.food_diary_sanctions(admin_input boolean)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401'; end if;
  if admin_input and not exists(select from food_diary.staff where member_id=food_diary.active_uid())
    then raise sqlstate 'PT403'; end if;
  return (select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'kind',s.kind,'reason',s.reason,'createdAt',s.created_at,'expiresAt',s.expires_at,
    'xp',s.xp,'appealId',a.id,'appeal',a.reason,'decision',a.decision,'decisionReason',a.decision_reason,
    'expired',s.expires_at<=now(),'version',r.version)
    order by s.created_at desc,s.id),'[]'::jsonb))
    from food_diary.sanctions s join food_diary.reports r on r.id=s.report_id
    left join food_diary.appeals a on s.id=a.sanction_id
    where case when admin_input then a.id is not null and a.decision is null else s.member_id=food_diary.active_uid() end);
end
$$;

create or replace function public.food_diary_appeal(sanction_input uuid,reason_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401'; end if;
  if reason_input is null or length(reason_input)>1000 or reason_input !~ '[^[:space:]]'
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  if not exists(select from food_diary.sanctions where id=sanction_input and member_id=food_diary.active_uid())
    then raise sqlstate 'PT404'; end if;
  insert into food_diary.appeals(sanction_id,member_id,reason,request_key)
    values(sanction_input,food_diary.active_uid(),trim(reason_input),key_input) on conflict do nothing returning id into result;
  if not found then
    select id into result from food_diary.appeals where member_id=food_diary.active_uid() and request_key=key_input
      and sanction_id=sanction_input and reason=trim(reason_input);
    if not found then raise sqlstate 'PT409'; end if;
  end if;
  return jsonb_build_object('id',result,'status','pending');
end
$$;

create or replace function public.food_diary_decide_appeal(appeal_input uuid,action_input text,
  reason_input text,version_input integer,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  appeal food_diary.appeals;
  ticket uuid;
  prior food_diary.admin_audit;
begin
  perform 1 from food_diary.staff where member_id=food_diary.active_uid() and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if action_input is null or action_input not in ('accept','reject') or version_input is null
    or reason_input is null or length(reason_input)>1000 or reason_input !~ '[^[:space:]]'
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  select * into appeal from food_diary.appeals where id=appeal_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  if appeal.member_id=food_diary.active_uid() then raise sqlstate 'PT403'; end if;
  select report_id into ticket from food_diary.sanctions where id=appeal.sanction_id;
  select * into prior from food_diary.admin_audit where actor=food_diary.active_uid() and request_key=key_input;
  if found then
    if prior.report_id<>ticket or prior.action<>action_input or prior.reason<>trim(reason_input)
      or prior.version<>version_input+1 then raise sqlstate 'PT409'; end if;
  else
    if appeal.decision is not null then raise sqlstate 'PT409'; end if;
    update food_diary.reports set version=version+1 where id=ticket and version=version_input;
    if not found then raise sqlstate 'PT409'; end if;
    update food_diary.appeals set decision=action_input,decision_reason=trim(reason_input),decided_at=now()
      where id=appeal_input;
    if action_input='accept' then
      update food_diary.sanctions set overturned_at=now() where id=appeal.sanction_id;
    end if;
    insert into food_diary.admin_audit(report_id,version,actor,action,reason,request_key)
      values(ticket,version_input+1,food_diary.active_uid(),action_input,trim(reason_input),key_input);
  end if;
  return jsonb_build_object('id',appeal_input,'status',action_input);
exception when unique_violation then raise sqlstate 'PT409';
end
$$;
revoke all on function public.food_diary_sanction(uuid,text,text,integer,text,integer),
 public.food_diary_sanctions(boolean),public.food_diary_appeal(uuid,text,text),
 public.food_diary_decide_appeal(uuid,text,text,integer,text) from public,anon;
grant execute on function public.food_diary_sanction(uuid,text,text,integer,text,integer),
 public.food_diary_sanctions(boolean),public.food_diary_appeal(uuid,text,text),
 public.food_diary_decide_appeal(uuid,text,text,integer,text) to authenticated;
commit;
