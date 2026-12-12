begin;
create table if not exists food_diary.withdrawal_challenges (
  member_id uuid primary key,
  challenge uuid not null default gen_random_uuid(),
  session_hash bytea not null,
  issued_at timestamptz not null default now()
);
revoke all on food_diary.withdrawal_challenges from public,anon,authenticated;

create or replace function public.food_diary_upload_actor()
returns jsonb language sql security definer set search_path='' as $$
  select jsonb_build_object('id',food_diary.active_uid())
$$;

create or replace function public.food_diary_begin_withdrawal()
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  sid text:=nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'session_id';
  token uuid;
begin
  if actor is null or coalesce(sid,'')='' then raise sqlstate 'PT401'; end if;
  insert into food_diary.withdrawal_challenges(member_id,session_hash)
    values(actor,sha256(convert_to(sid,'UTF8')))
    on conflict(member_id) do update set challenge=excluded.challenge,
      session_hash=excluded.session_hash,issued_at=excluded.issued_at
    where withdrawal_challenges.session_hash<>excluded.session_hash
      or withdrawal_challenges.issued_at<now()-interval '5 minutes'
    returning challenge into token;
  if not found then select challenge into token from food_diary.withdrawal_challenges where member_id=actor; end if;
  return jsonb_build_object('challenge',token);
end $$;

create or replace function public.food_diary_withdraw(challenge_input uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid();
  claims jsonb:=nullif(current_setting('request.jwt.claims',true),'')::jsonb;
  sid text:=claims->>'session_id';
  ticket food_diary.withdrawal_challenges;
  result jsonb:='{"status":"processing"}'::jsonb;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  perform pg_advisory_xact_lock(58341,hashtext(actor::text));
  if exists(select from food_diary.withdrawals where member_id=actor) then return result; end if;
  select * into ticket from food_diary.withdrawal_challenges where member_id=actor for update;
  if not found or ticket.challenge is distinct from challenge_input or ticket.issued_at<now()-interval '5 minutes'
    or coalesce(sid,'')='' or ticket.session_hash=sha256(convert_to(sid,'UTF8'))
    or not exists(select from jsonb_array_elements(claims->'amr') a where a->>'method' in ('password','oauth')
      and (a->>'timestamp')::bigint between floor(extract(epoch from ticket.issued_at)) and extract(epoch from now())+30)
    then raise sqlstate 'PT403'; end if;

  insert into food_diary.withdrawals(member_id) values(actor);
  delete from food_diary.withdrawal_challenges where member_id=actor;
  delete from food_diary.staff where member_id=actor;
  update food_diary.members set nickname='탈퇴 회원',profile_completed=false,
    activity_region=null,favorite_food=null,region_id=null where id=actor;
  delete from food_diary.follows where follower=actor or followed=actor;
  delete from food_diary.blocks where blocker=actor or blocked=actor;
  delete from food_diary.likes where member_id=actor or review_id in
    (select id from food_diary.reviews where member_id=actor);
  delete from food_diary.comments where member_id=actor or review_id in
    (select id from food_diary.reviews where member_id=actor);
  update food_diary.reports set reason='탈퇴 회원' where reporter=actor;
  update food_diary.appeals set reason='탈퇴 회원' where member_id=actor;
  delete from food_diary.review_requests where member_id=actor;
  delete from food_diary.captures where member_id=actor;
  delete from food_diary.reviews where member_id=actor;
  delete from food_diary.food_assets where member_id=actor;
  delete from food_diary.receipts where member_id=actor;
  delete from food_diary.menu_votes where voter_id=actor;
  delete from food_diary.menu_boards where candidate_id in
    (select id from food_diary.menu_candidates where contributor_id=actor);
  delete from food_diary.menu_votes where candidate_id in
    (select id from food_diary.menu_candidates c where c.contributor_id=actor
      and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id));
  delete from food_diary.menu_candidates c where contributor_id=actor
    and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id);
  delete from food_diary.store_submissions where author=actor;
  delete from food_diary.contribution_credits where member_id=actor;
  delete from food_diary.record_mission_credits where member_id=actor;
  delete from food_diary.visit_regions where visit_id in (select id from food_diary.visits where member_id=actor);
  delete from food_diary.visit_xp_ledger where visit_id in (select id from food_diary.visits where member_id=actor);
  delete from food_diary.visit_xp_slots where member_id=actor;
  delete from food_diary.visit_xp_days where member_id=actor;
  delete from food_diary.visits v where v.member_id=actor
    and not exists(select from food_diary.sanctions s where s.visit_id=v.id)
    and not exists(select from food_diary.revisit_decisions d where d.visit_id=v.id);
  -- Preserve references required by moderation records while removing private amounts.
  update food_diary.visits set paid_krw=null,request_key=null,created_at=null where member_id=actor;
  return result;
end $$;
revoke all on function public.food_diary_upload_actor(),public.food_diary_begin_withdrawal(),
  public.food_diary_withdraw(uuid) from public,anon;
grant execute on function public.food_diary_upload_actor(),public.food_diary_begin_withdrawal(),
  public.food_diary_withdraw(uuid) to authenticated;
commit;
