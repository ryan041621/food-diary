begin;
-- DEV-097 · 처리방침 4절의 1년 보관 기록을 매일 지운다. 이 파일에 적힌 대상 밖의 기록은 지우지 않는다.
-- 1) 탈퇴 1년 경과: 탈퇴 회원의 제재·이의 신청·재방문 판정과, 그 참조 때문에 남겨 둔 방문.
-- 2) 처리 완료 1년 경과: 신고와 처리 감사 기록. 완료 시각은 마지막 처리(복원·이의 결정 포함) 시각이다.
-- 탈퇴하지 않은 회원의 제재와 이의 신청은 남긴다. 제재를 지우면 회수한 XP가 되살아나기 때문이다.
alter table food_diary.sanctions alter column report_id drop not null;

create or replace function food_diary.expired_withdrawals()
returns setof uuid language sql stable set search_path='' as $$
  select member_id from food_diary.withdrawals where requested_at<now()-interval '1 year'
$$;

-- 감사 기록이 없는 처리 완료 신고는 완료 시각을 알 수 없어 지우지 않는다.
-- 'appeal:' 신고는 아래 food_diary_appeal이 만든 것이며 결정 전에는 감사 기록이 없다.
create or replace function food_diary.expired_reports()
returns setof uuid language sql stable set search_path='' as $$
  select r.id from food_diary.reports r
  where r.status='closed'
    and coalesce((select max(a.recorded_at) from food_diary.admin_audit a where a.report_id=r.id),
      case when r.request_key like 'appeal:%' then r.created_at end)<now()-interval '1 year'
    and not exists(select from food_diary.sanctions s join food_diary.appeals p on p.sanction_id=s.id
      where s.report_id=r.id and p.decision is null
        and s.member_id not in (select food_diary.expired_withdrawals()))
$$;

-- 삭제하지 않고 대상 건수만 센다.
create or replace function food_diary.retention_due()
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object(
    'sanctions',(select count(*) from food_diary.sanctions where member_id in (select food_diary.expired_withdrawals())),
    'appeals',(select count(*) from food_diary.appeals where member_id in (select food_diary.expired_withdrawals())),
    'revisits',(select count(*) from food_diary.revisit_decisions d join food_diary.visits v on v.id=d.visit_id
      where v.member_id in (select food_diary.expired_withdrawals())),
    'visits',(select count(*) from food_diary.visits where member_id in (select food_diary.expired_withdrawals())),
    'reports',(select count(*) from food_diary.expired_reports()),
    'audits',(select count(*) from food_diary.admin_audit where report_id in (select food_diary.expired_reports())))
$$;

create or replace function food_diary.purge_expired()
returns jsonb language plpgsql set search_path='' as $$
declare
  gone uuid[]:=array(select food_diary.expired_withdrawals());
  tickets uuid[];
  sanctions_n integer; appeals_n integer; revisits_n integer; visits_n integer; reports_n integer; audits_n integer;
begin
  delete from food_diary.appeals where member_id=any(gone);
  get diagnostics appeals_n=row_count;
  delete from food_diary.sanctions where member_id=any(gone);
  get diagnostics sanctions_n=row_count;
  delete from food_diary.revisit_decisions d using food_diary.visits v where v.id=d.visit_id and v.member_id=any(gone);
  get diagnostics revisits_n=row_count;
  delete from food_diary.visits where member_id=any(gone);
  get diagnostics visits_n=row_count;

  -- 잠근 뒤 새 문장에서 다시 판정해, 동시에 들어온 복원·이의 신청이 있는 신고는 남긴다.
  tickets:=array(select id from food_diary.reports where id in (select food_diary.expired_reports())
    for update skip locked);
  perform 1 from food_diary.sanctions where report_id=any(tickets) for update;
  tickets:=array(select e from food_diary.expired_reports() e where e=any(tickets));

  -- 숨김 상태(hidden_at)는 유지하고 사라질 신고와의 연결만 끊는다.
  update food_diary.reviews set hidden_by_report=null where hidden_by_report=any(tickets);
  update food_diary.comments set hidden_by_report=null where hidden_by_report=any(tickets);
  update food_diary.sanctions set report_id=null where report_id=any(tickets);
  delete from food_diary.admin_audit where report_id=any(tickets);
  get diagnostics audits_n=row_count;
  delete from food_diary.reports where id=any(tickets);
  get diagnostics reports_n=row_count;
  return jsonb_build_object('sanctions',sanctions_n,'appeals',appeals_n,'revisits',revisits_n,
    'visits',visits_n,'reports',reports_n,'audits',audits_n);
end $$;
revoke all on function food_diary.expired_withdrawals(),food_diary.expired_reports(),
  food_diary.retention_due(),food_diary.purge_expired() from public,anon,authenticated;

-- 근거 신고가 지워진 제재도 회원의 내역에 계속 보인다.
create or replace function public.food_diary_sanctions(admin_input boolean)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401'; end if;
  if admin_input and not exists(select from food_diary.staff where member_id=food_diary.active_uid())
    then raise sqlstate 'PT403'; end if;
  return (select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'kind',s.kind,'reason',s.reason,'createdAt',s.created_at,'expiresAt',s.expires_at,
    'xp',s.xp,'appealId',a.id,'appeal',a.reason,'decision',a.decision,'decisionReason',a.decision_reason,
    'expired',s.expires_at<=now(),'version',coalesce(r.version,1))
    order by s.created_at desc,s.id),'[]'::jsonb))
    from food_diary.sanctions s left join food_diary.reports r on r.id=s.report_id
    left join food_diary.appeals a on s.id=a.sanction_id
    where case when admin_input then a.id is not null and a.decision is null else s.member_id=food_diary.active_uid() end);
end
$$;

-- 약관 11조의 이의 신청은 기한이 없다. 근거 신고가 지워진 뒤 신청하면 결정과 감사 기록을 남길 신고를 새로 만든다.
create or replace function public.food_diary_appeal(sanction_input uuid,reason_input text,key_input text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  result uuid;
  target food_diary.sanctions;
  ticket uuid;
begin
  if food_diary.active_uid() is null then raise sqlstate 'PT401'; end if;
  if reason_input is null or length(reason_input)>1000 or reason_input !~ '[^[:space:]]'
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  select * into target from food_diary.sanctions where id=sanction_input and member_id=food_diary.active_uid() for update;
  if not found then raise sqlstate 'PT404'; end if;
  insert into food_diary.appeals(sanction_id,member_id,reason,request_key)
    values(sanction_input,food_diary.active_uid(),trim(reason_input),key_input) on conflict do nothing returning id into result;
  if not found then
    select id into result from food_diary.appeals where member_id=food_diary.active_uid() and request_key=key_input
      and sanction_id=sanction_input and reason=trim(reason_input);
    if not found then raise sqlstate 'PT409'; end if;
  elsif target.report_id is null then
    insert into food_diary.reports(reporter,entity_type,entity_id,reason,request_key,status)
      values(target.member_id,'member',target.member_id,'보관 기간이 지난 신고의 이의 신청','appeal:'||result,'closed')
      returning id into ticket;
    update food_diary.sanctions set report_id=ticket where id=target.id;
  end if;
  return jsonb_build_object('id',result,'status','pending');
end
$$;

-- 매일 한국 시간 04:30에 실행한다. pg_cron이 없는 격리 DB에서는 예약만 건너뛴다.
-- 처음 켤 때 이미 대상이 있으면 전체를 취소한다. 지운 기록은 되돌릴 수 없으므로 먼저 확인한다.
do $$
declare due jsonb:=food_diary.retention_due();
begin
  if not exists(select from pg_available_extensions where name='pg_cron') then return; end if;
  if exists(select from jsonb_each_text(due) where value::bigint>0) then
    raise exception '삭제 대상이 이미 있어 예약하지 않았습니다: %',due;
  end if;
  create extension if not exists pg_cron;
  perform cron.schedule('food-diary-retention','30 19 * * *','select food_diary.purge_expired()');
end $$;
commit;
