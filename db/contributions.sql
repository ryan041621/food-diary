begin;
-- A menu change can pay the author through only one path, regardless of page count.
create table if not exists food_diary.contribution_credits (
  member_id uuid not null references food_diary.members,
  event_id uuid not null,
  kind text not null,
  day date not null,
  slot integer not null check(slot between 1 and 5),
  xp integer not null check(xp>0),
  rule_version integer not null,
  primary key(member_id,event_id),
  unique(member_id,kind,day,slot)
);
revoke all on food_diary.contribution_credits from public,anon,authenticated;

create or replace function food_diary.credit_change(actor uuid,event_input uuid,category text,at_time timestamptz)
returns void language plpgsql set search_path='' as $$
declare
  reward integer;
  cap integer;
  local_day date:=(at_time at time zone 'Asia/Seoul')::date;
begin
  select points,maximum into strict reward,cap from (values
    ('board',20,3),('store',50,2),('correction',20,2),('menu',10,5),('price',10,3),('vote',5,5)
  ) rules(label,points,maximum) where label=category;
  perform from food_diary.members where id=actor for no key update;
  if not found or exists(select from food_diary.withdrawals where member_id=actor) then return; end if;
  insert into food_diary.contribution_credits(member_id,event_id,kind,day,slot,xp,rule_version)
    select actor,event_input,category,local_day,n,reward,1 from generate_series(1,cap) n
    where not exists(select from food_diary.contribution_credits
      where member_id=actor and kind=category and day=local_day and slot=n)
    order by n limit 1 on conflict do nothing;
end $$;

create or replace function food_diary.credit_store_submission()
returns trigger language plpgsql set search_path='' as $$
begin
  perform food_diary.credit_change(new.author,new.id,
    case when new.correction_id is null then 'store' else 'correction' end,new.decided_at);
  return new;
end $$;
drop trigger if exists credit_store_submission on food_diary.store_submissions;
create trigger credit_store_submission after update on food_diary.store_submissions
  for each row when (old.decided_at is null and new.store_id is not null)
  execute function food_diary.credit_store_submission();

create or replace function food_diary.credit_menu_change()
returns trigger language plpgsql set search_path='' as $$
declare
  author uuid;
  category text;
  participant uuid;
begin
  select contributor_id into strict author from food_diary.menu_candidates where id=new.candidate_id;
  if new.approved then
    category:=case when exists(select from food_diary.menu_boards where candidate_id=new.candidate_id)
      then 'board' else new.change_kind end;
  end if;
  -- Lock all recipients in a consistent order before mission processing.
  for participant in
    select voter_id from food_diary.menu_votes where candidate_id=new.candidate_id
      and agrees=new.approved and voter_id<>author and voter_id is distinct from auth.uid()
    union select author order by 1
  loop
    if participant<>author then
      perform food_diary.credit_change(participant,new.candidate_id,'vote',new.reviewed_at);
    elsif category is not null then
      perform food_diary.credit_change(author,new.candidate_id,category,new.reviewed_at);
    else
      perform from food_diary.members where id=author for no key update;
    end if;
  end loop;
  return new;
end $$;
drop trigger if exists credit_change on food_diary.menu_decisions;
create trigger credit_change after insert on food_diary.menu_decisions
  for each row execute function food_diary.credit_menu_change();
revoke all on function food_diary.credit_change(uuid,uuid,text,timestamptz),
  food_diary.credit_menu_change(),food_diary.credit_store_submission() from public,anon,authenticated;
commit;
