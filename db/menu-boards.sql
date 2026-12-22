begin;
create table if not exists food_diary.menu_boards (
  id uuid primary key,
  candidate_id uuid not null references food_diary.menu_candidates,
  position integer not null check(position between 1 and 6),
  sha256 text not null unique check(sha256 ~ '^[0-9a-f]{64}$'),
  unique(candidate_id,position)
);
revoke all on food_diary.menu_boards from public,anon,authenticated;
alter table food_diary.menu_decisions add column if not exists moderator_id uuid references food_diary.members;
alter table food_diary.menu_decisions add column if not exists reason text;
alter table food_diary.menu_decisions add column if not exists decision_key text;
create unique index if not exists menu_moderator_key on food_diary.menu_decisions(moderator_id,decision_key);

create or replace function public.food_diary_submit_board(store_input uuid,name_input text,
  price_input integer,boards_input jsonb,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  prior food_diary.menu_candidates;
  candidate uuid;
  signing_key text;
  board jsonb;
  ids uuid[]:='{}';
  uploaded uuid;
  digest text;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if coalesce(length(trim(name_input)),0) not between 1 and 120 or price_input<0
    or coalesce(length(key_input),0) not between 16 and 128
    or jsonb_typeof(boards_input) is distinct from 'array' then raise sqlstate 'PT400'; end if;
  if jsonb_array_length(boards_input)>6 then raise sqlstate 'PT400'; end if;
  perform 1 from food_diary.members where id=actor and profile_completed for no key update;
  if not found then raise sqlstate 'PT403'; end if;
  if not exists(select from food_diary.stores where id=store_input) then raise sqlstate 'PT404'; end if;
  select secret into signing_key from food_diary.photo_signing;
  for board in select value from jsonb_array_elements(boards_input) loop
    uploaded:=(board->>'id')::uuid;
    digest:=board->>'hash_input';
    if uploaded is null or uploaded=any(ids) or digest is null or digest !~ '^[a-f0-9]{64}$'
      then raise sqlstate 'PT400'; end if;
    if signing_key is null or (board->>'proof_input') is distinct from encode(extensions.hmac(
      'menu:'||actor||':'||uploaded||':'||digest,signing_key,'sha256'),'hex') then raise sqlstate 'PT403'; end if;
    ids:=array_append(ids,uploaded);
  end loop;
  select * into prior from food_diary.menu_candidates where contributor_id=actor and request_key=key_input;
  if found then
    if (prior.store_id,prior.name,prior.price_krw) is distinct from (store_input,trim(name_input),price_input)
      or ids<>array(select id from food_diary.menu_boards where candidate_id=prior.id order by position)
      then raise sqlstate 'PT409'; end if;
    candidate:=prior.id;
  else
    if exists(select from food_diary.sanctions where member_id=actor and kind='restrict'
      and overturned_at is null and expires_at>now()) then raise sqlstate 'PT423'; end if;
    perform pg_advisory_xact_lock(hashtext(store_input::text),hashtext(lower(trim(name_input))));
    if exists(select from food_diary.menu_candidates c where c.store_id=store_input and c.contributor_id=actor
      and lower(trim(c.name))=lower(trim(name_input)) and c.price_krw is not distinct from price_input
      and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id)) then raise sqlstate 'PT409'; end if;
    insert into food_diary.menu_candidates(store_id,contributor_id,name,price_krw,request_key)
      values(store_input,actor,trim(name_input),price_input,key_input) returning id into candidate;
    insert into food_diary.menu_boards(id,candidate_id,position,sha256)
      select (item->>'id')::uuid,candidate,seq,item->>'hash_input'
      from jsonb_array_elements(boards_input) with ordinality as t(item,seq);
  end if;
  return jsonb_build_object('id',candidate,'status',coalesce((select case when approved then 'accepted'
    else 'rejected' end from food_diary.menu_decisions where candidate_id=candidate),'pending'));
exception when unique_violation then raise sqlstate 'PT409';
  when invalid_text_representation then raise sqlstate 'PT400';
end $$;

create or replace function public.food_diary_board_owner(photo_input uuid)
returns uuid language sql stable security definer set search_path='' as $$
  select c.contributor_id from food_diary.menu_boards b join food_diary.menu_candidates c on c.id=b.candidate_id
    where b.id=photo_input and (c.contributor_id=food_diary.active_uid() or (
      exists(select from food_diary.staff where member_id=food_diary.active_uid() and role='moderator')
      and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id)))
$$;

create or replace function public.food_diary_menu_queue()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role='moderator')
    then raise sqlstate 'PT403'; end if;
  return jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(q) order by q."createdAt",q.id) from (
    select c.id,c.created_at as "createdAt",s.name as "storeName",s.address,s.state as "storeState",c.name,c.price_krw as "priceKrw",
      array(select id from food_diary.menu_boards where candidate_id=c.id order by position) as "boardIds",
      (select count(*) from food_diary.menu_votes where candidate_id=c.id and agrees) as agreements,
      (select count(*) from food_diary.menu_votes where candidate_id=c.id and not agrees) as disagreements
    from food_diary.menu_candidates c join food_diary.stores s on s.id=c.store_id
    where c.contributor_id<>food_diary.active_uid() and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id)
    order by c.created_at,c.id limit 20
  ) q),'[]'::jsonb));
end $$;

create or replace function public.food_diary_decide_menu(candidate_input uuid,approve_input boolean,reason_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  author_id uuid;
  prior food_diary.menu_decisions;
begin
  perform 1 from food_diary.staff where member_id=actor and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if coalesce(length(key_input),0) not between 16 and 128 or approve_input is null or coalesce(length(trim(reason_input)),0) not between 1 and 500 then raise sqlstate 'PT400'; end if;
  select contributor_id into author_id from food_diary.menu_candidates where id=candidate_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  if author_id=actor then raise sqlstate 'PT403'; end if;
  select * into prior from food_diary.menu_decisions where candidate_id=candidate_input;
  if found then
    if (prior.moderator_id,prior.approved,prior.reason) is distinct from (actor,approve_input,trim(reason_input))
      then raise sqlstate 'PT409'; end if;
  else
    perform food_diary.review_menu_candidate(candidate_input,approve_input);
    update food_diary.menu_decisions set moderator_id=actor,reason=trim(reason_input),decision_key=key_input where candidate_id=candidate_input;
  end if;
  return jsonb_build_object('id',candidate_input,'status',case when approve_input then 'accepted' else 'rejected' end);
exception when unique_violation then raise sqlstate 'PT409';
end $$;
revoke all on function public.food_diary_submit_board(uuid,text,integer,jsonb,text),public.food_diary_board_owner(uuid),
  public.food_diary_menu_queue(),public.food_diary_decide_menu(uuid,boolean,text,text) from public,anon;
grant execute on function public.food_diary_submit_board(uuid,text,integer,jsonb,text),public.food_diary_board_owner(uuid),
  public.food_diary_menu_queue(),public.food_diary_decide_menu(uuid,boolean,text,text) to authenticated;
commit;
