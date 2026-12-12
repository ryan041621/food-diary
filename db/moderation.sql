begin;
alter table food_diary.reports add column if not exists version integer not null default 1;
alter table food_diary.reports add column if not exists queue_no bigint generated always as identity;
create unique index if not exists reports_queue on food_diary.reports(queue_no);
alter table food_diary.reviews add column if not exists hidden_by_report uuid references food_diary.reports;
alter table food_diary.comments add column if not exists hidden_by_report uuid references food_diary.reports;

create table if not exists food_diary.admin_audit (
  report_id uuid not null references food_diary.reports,
  version integer not null,
  actor uuid not null references food_diary.members,
  action text not null check(action in ('dismiss','hide','restore')),
  reason text not null check(length(trim(reason)) between 1 and 1000),
  request_key text not null,
  recorded_at timestamptz not null default now(),
  primary key(report_id,version),
  unique(actor,request_key)
);
revoke all on food_diary.admin_audit from public,anon,authenticated;

create or replace function public.food_diary_admin_reports(status_input text,cursor_input text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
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

create or replace function public.food_diary_moderate(
  report_input uuid, action_input text, reason_input text, version_input integer, key_input text
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  operator_id uuid := food_diary.active_uid();
  ticket food_diary.reports;
  prior food_diary.admin_audit;
  hiding boolean := action_input='hide';
begin
  perform 1 from food_diary.staff where member_id=operator_id and role='moderator' for share;
  if not found then raise sqlstate 'PT403'; end if;
  if action_input is null or action_input not in ('dismiss','hide','restore')
    or reason_input is null or length(trim(reason_input)) not between 1 and 1000
    or reason_input !~ '[^[:space:]]' or version_input is null or version_input<1
    or key_input is null or length(key_input) not between 16 and 128 then raise sqlstate 'PT400'; end if;
  select * into ticket from food_diary.reports where id=report_input for update;
  if not found then raise sqlstate 'PT404'; end if;
  select * into prior from food_diary.admin_audit where actor=operator_id and request_key=key_input;
  if found then
    if prior.report_id<>report_input or prior.action<>action_input or prior.reason<>trim(reason_input)
      or prior.version<>version_input+1 then raise sqlstate 'PT409'; end if;
    return jsonb_build_object('id',report_input,'status','closed','version',prior.version);
  end if;
  if ticket.version<>version_input or (ticket.status='closed')<>(action_input='restore')
    then raise sqlstate 'PT409'; end if;
  if action_input<>'dismiss' then
    if ticket.entity_type='review' then
      update food_diary.reviews set hidden_at=case when hiding then now() end,
        hidden_by_report=case when hiding then report_input end
        where id=ticket.entity_id and ((hiding and hidden_at is null and visibility='public' and deleted_at is null)
          or (not hiding and hidden_by_report=report_input));
    elsif ticket.entity_type='comment' then
      update food_diary.comments set hidden_at=case when hiding then now() end,
        hidden_by_report=case when hiding then report_input end
        where id=ticket.entity_id and ((hiding and hidden_at is null) or (not hiding and hidden_by_report=report_input));
    else raise sqlstate 'PT400';
    end if;
    if not found then raise sqlstate 'PT409'; end if;
  end if;
  update food_diary.reports set status='closed',version=version+1 where id=report_input;
  insert into food_diary.admin_audit(report_id,version,actor,action,reason,request_key)
    values(report_input,version_input+1,operator_id,action_input,trim(reason_input),key_input);
  return jsonb_build_object('id',report_input,'status','closed','version',version_input+1);
exception when unique_violation then raise sqlstate 'PT409';
end
$$;
revoke all on function public.food_diary_admin_reports(text,text),
  public.food_diary_moderate(uuid,text,text,integer,text) from public,anon;
grant execute on function public.food_diary_admin_reports(text,text),
  public.food_diary_moderate(uuid,text,text,integer,text) to authenticated;
commit;
