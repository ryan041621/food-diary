-- QA-104 · 읽기 전용. food_diary 스키마와 public.food_diary_* 함수의 구조 지문.
-- 회원 데이터는 읽지 않습니다. 결과 한 줄(json)을 백업 매니페스트와 복원본에서 비교합니다.
select jsonb_build_object(
  'columns', (select jsonb_agg(format('%s.%s %s%s%s', c.relname, a.attname,
      format_type(a.atttypid, a.atttypmod), case when a.attnotnull then ' not null' else '' end,
      case when a.attgenerated <> '' then ' generated' when a.attidentity <> '' then ' identity' else '' end)
      order by c.relname, a.attname)
    from pg_attribute a join pg_class c on c.oid = a.attrelid join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'food_diary' and c.relkind in ('r','p') and a.attnum > 0 and not a.attisdropped),
  'constraints', (select jsonb_agg(format('%s %s', r.relname, pg_get_constraintdef(k.oid)) order by 1)
    from pg_constraint k join pg_class r on r.oid = k.conrelid join pg_namespace n on n.oid = r.relnamespace
    where n.nspname = 'food_diary' and k.contype <> 'n'),
  'indexes', (select jsonb_agg(pg_get_indexdef(i.indexrelid) order by 1)
    from pg_index i join pg_class c on c.oid = i.indrelid join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'food_diary'),
  'triggers', (select jsonb_agg(format('%s %s', c.relname, pg_get_triggerdef(t.oid)) order by 1)
    from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'food_diary' and not t.tgisinternal),
  'functions', (select jsonb_agg(format('%s.%s(%s) %s', n.nspname, p.proname, pg_get_function_identity_arguments(p.oid),
      md5(replace(pg_get_functiondef(p.oid), chr(13), ''))) order by 1)
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where p.prokind in ('f','p') and (n.nspname = 'food_diary' or (n.nspname = 'public' and p.proname like 'food_diary%'))),
  'grants', (select jsonb_agg(format('%s(%s) anon=%s authenticated=%s', p.proname, pg_get_function_identity_arguments(p.oid),
      has_function_privilege('anon', p.oid, 'execute'), has_function_privilege('authenticated', p.oid, 'execute')) order by 1)
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like 'food_diary%'),
  'tables', (select jsonb_agg(c.relname order by 1) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'food_diary' and c.relkind in ('r','p'))
) as fingerprint;
