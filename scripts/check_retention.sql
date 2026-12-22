-- DEV-097 · 읽기 전용. 1년 보관 기록 정기 삭제의 남은 대상 건수와 최근 실행 결과. 식별자는 출력하지 않는다.
-- db/retention.sql 적용 후 SQL Editor(postgres 권한)에서 실행한다. 관리 API의 read_only 조회는 함수 권한이 없어 거절된다.
-- 매일 실행이 정상이면 대상은 하루 안에 0으로 돌아온다.
select food_diary.retention_due() as due,
  (select jsonb_agg(jsonb_build_object('schedule',schedule,'active',active)) from cron.job
    where jobname='food-diary-retention') as job,
  (select jsonb_build_object('status',d.status,'startedAt',d.start_time) from cron.job_run_details d
    join cron.job j on j.jobid=d.jobid where j.jobname='food-diary-retention'
    order by d.start_time desc limit 1) as last_run;
