-- UI-055–067: private reviews before a menu is approved, comment counts,
-- sanction targets, pending counts for staff and the review count of a visit.
-- Safe to run again. Requires review-tags.sql and store-location-candidates.sql.
begin;

-- UI-060: a member may type a menu name for a private review. MENU-01 still
-- decides what enters the shared catalog, so such a review cannot be public.
alter table food_diary.reviews add column if not exists custom_menu text;
alter table food_diary.reviews alter column menu_id drop not null;
do $$ begin
  if not exists(select from pg_constraint where conname='review_menu_source'
      and conrelid='food_diary.reviews'::regclass) then
    alter table food_diary.reviews add constraint review_menu_source check (
      (menu_id is null)=(custom_menu is not null)
      and (custom_menu is null or visibility='private' and length(trim(custom_menu)) between 1 and 120));
  end if;
end $$;

-- Once the same name is approved for the store, the review uses that menu.
create or replace function food_diary.link_custom_reviews() returns trigger
language plpgsql set search_path='' as $$
begin
  update food_diary.reviews r set menu_id=m.id,custom_menu=null
    from food_diary.menus m where m.id=new.menu_id and r.store_id=m.store_id
      and lower(trim(r.custom_menu))=lower(trim(m.name));
  return new;
end $$;
revoke all on function food_diary.link_custom_reviews() from public,anon,authenticated;
create or replace trigger link_custom_reviews after insert on food_diary.menu_decisions
  for each row when (new.approved) execute function food_diary.link_custom_reviews();

-- Same checks, XP and retry rules as food_diary_save_review.
create or replace function public.food_diary_save_custom_review(
  visit_input uuid,name_input text,photo_input uuid,hash_input text,proof_input text,
  stars_input numeric,body_input text,key_input text,tags_input text[],pilot_input boolean
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  label text:=trim(name_input);
  store uuid;
  menu uuid;
  signing_key text;
  pattern text;
  signature text:=proof_input;
  previous food_diary.review_requests%rowtype;
  payload_json jsonb;
  result_json jsonb;
  created uuid;
begin
  if actor is null then raise sqlstate 'PT401'; end if;
  if pilot_input is null or coalesce(length(label),0) not between 1 and 120
    or not food_diary.valid_review_tags(tags_input)
    or photo_input is null or hash_input is null or hash_input !~ '^[0-9a-f]{64}$'
    or stars_input is null or stars_input not between 1 and 5 or stars_input<>trunc(stars_input)
    or length(body_input)>1000
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  if pilot_input then signing_key:=food_diary.pilot_token();
  else select secret into signing_key from food_diary.photo_signing; end if;
  if signing_key is null then raise sqlstate 'PT503'; end if;
  if proof_input ~ '^[01]{64}:[a-f0-9]{64}$' then
    pattern:=split_part(proof_input,':',1);
    signature:=split_part(proof_input,':',2);
  end if;
  if signature is distinct from encode(extensions.hmac(
      actor::text||':'||photo_input::text||':'||hash_input||coalesce(':'||pattern,''),signing_key,'sha256'),'hex')
    then raise sqlstate 'PT403'; end if;
  select store_id into store from food_diary.visits where id=visit_input and member_id=actor for update;
  if not found then raise sqlstate 'PT404'; end if;
  payload_json:=jsonb_build_array(visit_input,'custom',label,photo_input,hash_input,stars_input,body_input);
  select * into previous from food_diary.review_requests where member_id=actor and request_key=key_input;
  if found then
    if previous.payload<>payload_json or coalesce(previous.initial_tags,'{}'::text[]) is distinct from tags_input
      then raise sqlstate 'PT409'; end if;
    return previous.result;
  end if;
  -- The name may already be approved, or be approved while this runs.
  perform pg_advisory_xact_lock(hashtext(store::text),hashtext(lower(label)));
  select id into menu from food_diary.menus where store_id=store
    and lower(trim(name))=lower(label) order by id limit 1;
  update food_diary.visits v set activity_date=(v.created_at at time zone 'Asia/Seoul')::date
    where v.id=visit_input and v.verification='general' and v.created_at is not null
      and v.activity_date<>(v.created_at at time zone 'Asia/Seoul')::date
      and not exists(select from food_diary.visit_xp_slots s where s.visit_id=v.id);
  insert into food_diary.food_assets(id,member_id,storage_key,sha256,pattern_v1)
    values(photo_input,actor,'food/'||actor||'/'||photo_input||'.png',hash_input,pattern::bit(64));
  insert into food_diary.reviews(member_id,store_id,visit_id,menu_id,custom_menu,food_asset_id,stars,body,visibility,tags)
    values(actor,store,visit_input,menu,case when menu is null then label end,photo_input,stars_input,body_input,'private',tags_input)
    returning id into created;
  select jsonb_build_object('id',created,'xpGranted',granted,'xpStatus',status) into result_json
    from food_diary.award_visit_xp(visit_input,actor);
  result_json:=result_json||jsonb_build_object('missionXp',
    food_diary.credit_record_missions(actor,(now() at time zone 'Asia/Seoul')::date));
  insert into food_diary.review_requests(member_id,request_key,payload,result,initial_tags)
    values(actor,key_input,payload_json,result_json,tags_input);
  return result_json;
exception when unique_violation then raise sqlstate 'PT409';
end $$;

create or replace function public.food_diary_change_review(review_input uuid, action_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
  if action_input is null or action_input not in ('private','public','delete') then raise sqlstate 'PT400'; end if;
  if action_input='public' and exists(select from food_diary.reviews where id=review_input
      and member_id=food_diary.active_uid() and deleted_at is null and menu_id is null)
    then raise sqlstate 'PT424'; end if;
  update food_diary.reviews set
    visibility = case when action_input = 'delete' then 'private' else action_input end,
    deleted_at = case when action_input = 'delete' then now() end
    where member_id = food_diary.active_uid() and id = review_input and deleted_at is null;
  if not found then raise sqlstate 'PT404'; end if;
  return jsonb_build_object('id',review_input);
end $$;

create or replace function public.food_diary_calendar(month_input text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
as $$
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
        select jsonb_agg(jsonb_build_object('menuName',coalesce(m.name,r.custom_menu),'stars',r.stars,
          'foodUploadId',r.food_asset_id) order by r.created_at desc,r.id)
        from food_diary.reviews r left join food_diary.menus m on m.id = r.menu_id
        where r.visit_id = v.id and r.member_id = v.member_id and r.deleted_at is null
      ), '[]'::jsonb))
      order by v.recorded_date desc, v.created_at desc, v.id desc), '[]'::jsonb))
    from food_diary.visits v join food_diary.stores s on s.id = v.store_id
    where v.member_id = food_diary.active_uid() and v.recorded_date >= first_day
      and v.recorded_date < first_day + interval '1 month'
  );
end
$$;

create or replace function public.food_diary_visit_reviews(visit_input uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
as $$
  select jsonb_build_object('tagOptions',food_diary.review_tag_options(),'customMenu',true,
    'verification',v.verification,'gpsStatus',
    case
      when v.verification<>'general' or exists(select from food_diary.revisit_decisions d where d.visit_id=v.id) then 'closed'
      when v.recorded_date<>(now() at time zone 'Asia/Seoul')::date or v.activity_date<>v.recorded_date then 'not_today'
      when not exists(select from food_diary.store_locations l join food_diary.stores s on s.id=l.store_id
        where l.store_id=v.store_id and s.state='active') then 'no_location'
      else 'ready' end,
    'items',coalesce((
    select jsonb_agg(jsonb_build_object('id',r.id,'menuName',coalesce(m.name,r.custom_menu),'menuPending',r.menu_id is null,'stars',r.stars,
      'tags',r.tags,'body',r.body,'visibility',r.visibility,'foodUploadId',r.food_asset_id)
      order by r.created_at desc,r.id)
    from food_diary.reviews r left join food_diary.menus m on m.id = r.menu_id
    where r.visit_id = v.id and r.member_id = food_diary.active_uid() and r.deleted_at is null
  ),'[]'::jsonb)) from food_diary.visits v where v.id = visit_input and v.member_id = food_diary.active_uid()
$$;

create or replace function public.food_diary_visit(visit_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
as $$
  select jsonb_build_object('id',v.id,'storeId',v.store_id,'storeName',s.name,'storeAddress',s.address,'recordedDate',v.recorded_date,
    'paidKrw',v.paid_krw,'verification',v.verification,'expenseVersion',v.expense_version,'receiptUploadId',r.id,
    'privateNote',v.private_note,'reviewCount',(select count(*) from food_diary.reviews w
      where w.visit_id=v.id and w.member_id=v.member_id and w.deleted_at is null),'canMove',v.verification='general' and food_diary.unlinked(v.id))
  from food_diary.visits v join food_diary.stores s on s.id=v.store_id
    left join food_diary.receipts r on r.visit_id=v.id and r.member_id=v.member_id and r.retired_at is null
  where v.id=$1 and v.member_id=food_diary.active_uid()
$$;

-- UI-064: the count follows the same visibility rules as the comment list.

create or replace function public.food_diary_feed(review_input uuid, region_input uuid, cursor_input text, query_input text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
as $$
declare
  cursor_time timestamptz;
  cursor_id uuid;
  term text := lower(trim(coalesce(query_input,'')));
begin
  if length(term)>120 then raise sqlstate 'PT400'; end if;
  if cursor_input is not null then
    if length(cursor_input)>100 or split_part(cursor_input,'|',3)<>'' then raise sqlstate 'PT400'; end if;
    begin
      cursor_time := split_part(cursor_input,'|',1)::timestamptz;
      cursor_id := split_part(cursor_input,'|',2)::uuid;
    exception when data_exception then raise sqlstate 'PT400';
    end;
  end if;
  return (
    with page as (
      select r.id,r.created_at,jsonb_strip_nulls(jsonb_build_object(
        'id',r.id,'memberId',m.id,'nickname',m.nickname,'storeId',s.id,'storeName',s.name,
        'menuId',u.id,'menuName',u.name,'stars',r.stars,'tags',r.tags,'body',r.body,
        'liked',exists(select from food_diary.likes l where l.review_id=r.id and l.member_id=food_diary.active_uid()),
        'likeCount',(select count(*) from food_diary.likes l where l.review_id=r.id
          and not food_diary.blocked_pair(food_diary.active_uid(),l.member_id)),
        'commentCount',(select count(*) from food_diary.comments c where c.review_id=r.id and c.hidden_at is null
          and not food_diary.blocked_pair(food_diary.active_uid(),c.member_id)
          and not food_diary.blocked_pair(r.member_id,c.member_id)),
        'following',exists(select from food_diary.follows f where f.follower=food_diary.active_uid() and f.followed=m.id),
        'visibility','public','foodUploadId',r.food_asset_id,'createdAt',r.created_at
      )) as item
      from food_diary.reviews r join food_diary.members m on m.id=r.member_id
      join food_diary.stores s on s.id=r.store_id join food_diary.menus u on u.id=r.menu_id
      where r.deleted_at is null and r.hidden_at is null and r.visibility='public' and m.profile_completed
        and not food_diary.blocked_pair(food_diary.active_uid(),r.member_id)
        and (review_input is null or r.id=review_input)
        and (region_input is null or s.region_id=region_input)
        and (term='' or strpos(lower(m.nickname),term)>0 or strpos(lower(s.name),term)>0
          or strpos(lower(u.name),term)>0 or strpos(lower(s.address),term)>0)
        and (cursor_id is null or (r.created_at,r.id)<(cursor_time,cursor_id))
      order by r.created_at desc,r.id desc limit 21
    ), shown as (select * from page order by created_at desc,id desc limit 20)
    select jsonb_build_object('items',coalesce(jsonb_agg(item order by created_at desc,id desc),'[]'::jsonb),
      'nextCursor',case when (select count(*) from page)>20 then
        (select created_at::text || '|' || id::text from shown order by created_at,id limit 1) end)
    from shown
  );
end
$$;

-- UI-065: tell the member which content an action concerns. Staff see it only
-- while it is public, as in the report queue.

create or replace function public.food_diary_sanctions(admin_input boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
as $$
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401'; end if;
  if admin_input and not exists(select from food_diary.staff where member_id=food_diary.active_uid())
    then raise sqlstate 'PT403'; end if;
  return (select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'kind',s.kind,'reason',s.reason,'createdAt',s.created_at,'expiresAt',s.expires_at,
    'xp',s.xp,'appealId',a.id,'appeal',a.reason,'decision',a.decision,'decisionReason',a.decision_reason,
    'expired',s.expires_at<=now(),
    'target',(select case r.entity_type
      when 'review' then (select jsonb_build_object('type','review','storeName',p.name,
          'menuName',coalesce(m.name,w.custom_menu),'createdAt',w.created_at)
        from food_diary.reviews w join food_diary.stores p on p.id=w.store_id
        left join food_diary.menus m on m.id=w.menu_id
        where w.id=r.entity_id and w.deleted_at is null and (not admin_input or w.visibility='public'))
      when 'comment' then (select jsonb_build_object('type','comment','body',left(c.body,200),'createdAt',c.created_at)
        from food_diary.comments c join food_diary.reviews w on w.id=c.review_id
        where c.id=r.entity_id and w.deleted_at is null and (not admin_input or w.visibility='public'))
      when 'member' then jsonb_build_object('type','member') end),'version',coalesce(r.version,1))
    order by s.created_at desc,s.id),'[]'::jsonb))
    from food_diary.sanctions s left join food_diary.reports r on r.id=s.report_id
    left join food_diary.appeals a on s.id=a.sanction_id
    where case when admin_input then a.id is not null and a.decision is null else s.member_id=food_diary.active_uid() end);
end
$$;

-- UI-066: photos open through the public review route, never for private reviews.

create or replace function public.food_diary_admin_reports(status_input text, cursor_input text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
as $$
begin
  if not exists(select from food_diary.staff where member_id=food_diary.active_uid() and role in ('moderator','auditor'))
    then raise sqlstate 'PT403'; end if;
  if status_input is null or status_input not in ('pending','closed') or
    (cursor_input is not null and cursor_input !~ '^[1-9][0-9]{0,17}$') then raise sqlstate 'PT400'; end if;
  return (
    with page as (
      select * from food_diary.reports where status=status_input
        and (cursor_input is null or queue_no<cursor_input::bigint)
        order by queue_no desc limit 21
    ), shown as (select * from page order by queue_no desc limit 20)
    select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
      'id',p.id,'version',p.version,'status',p.status,'entityType',p.entity_type,
      'reason',p.reason,'createdAt',p.created_at,
      'content',case p.entity_type
        when 'review' then case when r.visibility='public' and r.deleted_at is null
          then concat(s.name,' · ',m.name,' · ',r.stars,'점 ',r.body) end
        when 'comment' then case when r.visibility='public' and r.deleted_at is null then c.body end
        when 'store' then (select name from food_diary.stores where id=p.entity_id)
        when 'menu' then (select name from food_diary.menus where id=p.entity_id)
        when 'member' then (select nickname from food_diary.members where id=p.entity_id)
      end,
      'photoReviewId',case when p.entity_type in ('review','comment') and r.visibility='public'
        and r.deleted_at is null and r.hidden_at is null
        and not food_diary.blocked_pair(food_diary.active_uid(),r.member_id) then r.id end,
      'photoComparison',case when p.entity_type='review' and p.status='pending'
        and r.visibility='public' and r.deleted_at is null and r.hidden_at is null
        and r.member_id<>food_diary.active_uid()
        and exists(select from food_diary.staff where member_id=food_diary.active_uid() and role='moderator')
        and not food_diary.blocked_pair(food_diary.active_uid(),r.member_id)
        then (select jsonb_build_object('reported',r.id,'candidate',other.id,
            'distance',bit_count(f.pattern_v1 # g.pattern_v1))
          from food_diary.food_assets f join food_diary.food_assets g on g.member_id=f.member_id
          join food_diary.reviews other on other.food_asset_id=g.id
          where f.id=r.food_asset_id and f.pattern_v1 is not null and g.pattern_v1 is not null
            and other.visit_id<>r.visit_id and other.visibility='public'
            and other.deleted_at is null and other.hidden_at is null
            and bit_count(f.pattern_v1 # g.pattern_v1)<=4
          order by bit_count(f.pattern_v1 # g.pattern_v1),other.created_at desc,other.id limit 1)
        end,
      'canRestore',coalesce(case when p.entity_type='comment' then c.hidden_by_report=p.id
        when p.entity_type='review' then r.hidden_by_report=p.id end,false),
      'history',coalesce((select jsonb_agg(jsonb_build_object('action',a.action,'reason',a.reason,
        'actor',a.actor,'recordedAt',a.recorded_at,'version',a.version) order by a.version)
        from food_diary.admin_audit a where a.report_id=p.id),'[]'::jsonb)
    ) order by p.queue_no desc),'[]'::jsonb),'nextCursor',
      case when (select count(*) from page)>20 then min(p.queue_no)::text end)
    from shown p
    left join food_diary.comments c on p.entity_type='comment' and p.entity_id=c.id
    left join food_diary.reviews r on r.id=case when p.entity_type='review' then p.entity_id else c.review_id end
    left join food_diary.stores s on s.id=r.store_id
    left join food_diary.menus m on m.id=r.menu_id
  );
end
$$;

-- What the queues above would list for the signed-in staff member.
create or replace function public.food_diary_admin_pending()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  actor uuid:=food_diary.active_uid();
  staff_role text;
begin
  select role into staff_role from food_diary.staff where member_id=actor;
  if staff_role is null or staff_role not in ('moderator','auditor') then raise sqlstate 'PT403'; end if;
  return jsonb_build_object(
    'reports',(select count(*) from food_diary.reports where status='pending'),
    'appeals',(select count(*) from food_diary.appeals where decision is null))
    || case when staff_role='moderator' then jsonb_build_object(
      'menus',(select count(*) from food_diary.menu_candidates c where c.contributor_id<>actor
        and not exists(select from food_diary.menu_decisions d where d.candidate_id=c.id)),
      'revisits',(select count(*) from food_diary.visits v
        join food_diary.captures c on c.visit_id=v.id and c.outcome='pending'
        join food_diary.reviews r on r.food_asset_id=c.photo_id
        where v.verification='pending' and v.member_id<>actor),
      'stores',(select count(*) from food_diary.store_submissions
        where decided_at is null and author<>actor)) else '{}'::jsonb end;
end $$;

revoke all on function
  public.food_diary_save_custom_review(uuid,text,uuid,text,text,numeric,text,text,text[],boolean),
  public.food_diary_admin_pending() from public,anon;
grant execute on function
  public.food_diary_save_custom_review(uuid,text,uuid,text,text,numeric,text,text,text[],boolean),
  public.food_diary_admin_pending() to authenticated;

notify pgrst, 'reload schema';
commit;
