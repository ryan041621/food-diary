import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';

const sqlFile = path => readFile(new URL('../'+path, import.meta.url), 'utf8');
const key = label => (label+'-'+crypto.randomUUID()).slice(0,40);
const none = {sanctions:0,appeals:0,revisits:0,visits:0,reports:0,audits:0};

// DEV-097 · QA-134: 1년 보관 기록만 지우고 그 밖의 기록과 회수한 XP는 그대로 둔다.
test('retention deletes only records past the published one-year periods', async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar','rollout','guest-search','phase2','photo-pilot','diary-update','review-tags','store-location-candidates','retention'])
    await db.exec(await sqlFile('db/'+name+'.sql'));

  const one = async (sql, args=[]) => Object.values((await db.query(sql,args)).rows[0])[0];
  const count = (table, where='true', args=[]) => one(`select count(*)::int from ${table} where ${where}`,args);
  const as = async (member, sql, args) => {
    await one("select set_config('test.subject',$1,false)",[member]);
    await db.exec('set role authenticated');
    try { return await one(sql,args); } finally { await db.exec('reset role'); }
  };
  const due = () => one('select food_diary.retention_due()');
  const purge = () => one('select food_diary.purge_expired()');
  const inRollback = async fn => {
    await db.exec('begin');
    try { await fn(); } finally { await db.exec('rollback'); }
  };

  const member = name => one('insert into members(nickname,profile_completed) values($1,true) returning id',[name]);
  const writer = await member('writer'), leaver = await member('leaver'), recent = await member('recent'), reporter = await member('reporter'), mod = await member('moderator');
  await db.query("insert into staff values($1,'moderator')",[mod]);
  const store = await one("insert into stores(name,address,origin) values('Cafe','Street','admin_observed') returning id");
  const menu = await one("insert into menus(store_id,name) values($1,'Tea') returning id",[store]);
  const visitOf = (who, days=0) => one('insert into visits(member_id,store_id,recorded_date,activity_date) values($1,$2,current_date-$3::int,current_date-$3::int) returning id',[who,store,days]);
  let photos = 0;
  const reviewOf = async (who, visit) => {
    const hash = (++photos).toString(16).padStart(64,'0');
    const asset = await one('insert into food_assets(member_id,storage_key,sha256) values($1,$2,$3) returning id',[who,'food/'+hash,hash]);
    return one(`insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,body,visibility)
      values($1,$2,$3,$4,$5,5,'body','public') returning id`,[who,store,visit,menu,asset]);
  };
  const report = (type, target) => one('insert into reports(reporter,entity_type,entity_id,reason,request_key) values($1,$2,$3,$4,$5) returning id',[reporter,type,target,'check',key('report')]);
  const moderate = (id,action,version) => as(mod,'select public.food_diary_moderate($1,$2,$3,$4,$5)',[id,action,'reviewed',version,key(action)]);
  const sanction = async (id,kind,days=null) => {
    await as(mod,'select public.food_diary_sanction($1,$2,$3,1,$4,$5)',[id,kind,'reason',key(kind),days]);
    return one('select id from sanctions where report_id=$1',[id]);
  };
  const appeal = (who,id,k=key('appeal')) => as(who,'select public.food_diary_appeal($1,$2,$3)',[id,'please',k]);
  const age = (id, period) => db.query('update admin_audit set recorded_at=now()-$2::interval where report_id=$1',[id,period]);

  assert.deepEqual(await due(),none);
  assert.deepEqual(await purge(),none);

  await t.test('members, anonymous visitors and the public API cannot run it', async () => {
    for (const role of ['anon','authenticated']) {
      await db.exec('set role '+role);
      try { for (const fn of ['retention_due','purge_expired','expired_reports','expired_withdrawals'])
        await assert.rejects(one(`select food_diary.${fn}()`),{code:'42501'}); } finally { await db.exec('reset role'); }
    }
  });

  await t.test('closed reports go one year after their last action, everything else stays', () => inRollback(async () => {
    const visit = await visitOf(writer), hidden = await reviewOf(writer,visit), restored = await reviewOf(writer,visit);
    const old = await report('review',hidden), touched = await report('review',restored);
    const young = await report('member',writer), pending = await report('member',writer), unaudited = await report('member',writer);
    await moderate(old,'hide',1);
    await moderate(touched,'hide',1); await moderate(touched,'restore',2);
    await moderate(young,'dismiss',1);
    await age(old,'1 year 1 minute'); await age(young,'1 year -1 minute');
    // 숨김은 2년 전, 복원은 최근: 마지막 처리 시각이 기준이다.
    await db.query("update admin_audit set recorded_at=now()-interval '2 years' where report_id=$1 and version=2",[touched]);
    await db.query("update reports set created_at=now()-interval '3 years'");
    await db.query("update reports set status='closed' where id=$1",[unaudited]);
    const expected = {...none,reports:1,audits:1};
    assert.deepEqual(await due(),expected);
    assert.deepEqual(await purge(),expected);
    assert.deepEqual((await db.query('select id from reports')).rows.map(r=>r.id).sort(),[touched,young,pending,unaudited].sort());
    assert.equal(await count('admin_audit'),3);
    // 신고가 지워져도 숨긴 리뷰가 다시 공개되지 않는다.
    assert.equal(await count('reviews','id=$1 and hidden_at is not null and hidden_by_report is null',[hidden]),1);
    assert.deepEqual(await purge(),none);
  }));

  await t.test('a revoked XP decision outlives its report and can still be appealed', () => inRollback(async () => {
    const visit = await visitOf(writer), review = await reviewOf(writer,visit);
    await db.query('select * from food_diary.award_visit_xp($1,$2)',[visit,writer]);
    const id = await report('review',review), penalty = await sanction(id,'revoke_xp');
    await age(id,'2 years');
    assert.deepEqual(await purge(),{...none,reports:1,audits:1});
    assert.equal(await count('sanctions','id=$1 and report_id is null',[penalty]),1);
    assert.equal(await count('excluded_visit_xp','visit_id=$1',[visit]),1);
    const list = await as(writer,'select public.food_diary_sanctions(false)');
    assert.deepEqual(list.items.map(i=>[i.id,i.version]),[[penalty,1]]);

    const k = key('late'), filed = await appeal(writer,penalty,k);
    assert.deepEqual(await appeal(writer,penalty,k),filed);
    assert.equal(await count('reports'),1);
    await db.query("update reports set created_at=now()-interval '2 years'");
    assert.deepEqual(await purge(),none); // 결정 전에는 남는다.
    const [queued] = (await as(mod,'select public.food_diary_sanctions(true)')).items;
    await as(mod,'select public.food_diary_decide_appeal($1,$2,$3,$4,$5)',[filed.id,'accept','ok',queued.version,key('decide')]);
    assert.equal(await count('excluded_visit_xp','visit_id=$1',[visit]),0);
    assert.deepEqual(await purge(),none); // 결정 시각부터 다시 1년.
    await db.query("update admin_audit set recorded_at=now()-interval '2 years'");
    assert.deepEqual(await purge(),{...none,reports:1,audits:1});
    assert.equal(await count('appeals','decision is not null'),1);
  }));

  await t.test('an undecided appeal keeps the original report', () => inRollback(async () => {
    const id = await report('member',writer), penalty = await sanction(id,'warn');
    await appeal(writer,penalty);
    await age(id,'2 years');
    assert.deepEqual(await due(),none);
    assert.deepEqual(await purge(),none);
    assert.equal(await count('reports','id=$1',[id]),1);
  }));

  await t.test('withdrawn members lose retained references after one year only', () => inRollback(async () => {
    const ids = {};
    for (const who of [leaver,recent,writer]) {
      const visit = await visitOf(who), review = await reviewOf(who,visit), revisit = await visitOf(who,1);
      await db.query('select * from food_diary.award_visit_xp($1,$2)',[visit,who]);
      const penalty = await sanction(await report('review',review),'revoke_xp');
      await appeal(who,penalty);
      await db.query("insert into revisit_decisions values($1,$2,true,'ok')",[revisit,mod]);
      ids[who] = {visit,revisit};
    }
    for (const who of [leaver,recent]) {
      const session = async sid => {
        await one("select set_config('test.subject',$1,false)",[who]);
        await one("select set_config('request.jwt.claims',$1,false)",[JSON.stringify({
          session_id:sid,amr:[{method:'password',timestamp:Math.floor(Date.now()/1000)}]})]);
      };
      await db.exec('set role authenticated');
      await session('old');
      const {challenge} = await one('select public.food_diary_begin_withdrawal()');
      await session('fresh');
      await one('select public.food_diary_withdraw($1)',[challenge]);
      await db.exec('reset role');
    }
    assert.equal(await count('visits','member_id=$1',[leaver]),2);
    await db.query("update withdrawals set requested_at=now()-case when member_id=$1 then interval '1 year 1 minute' else interval '1 year -1 minute' end",[leaver]);
    const expected = {...none,sanctions:1,appeals:1,revisits:1,visits:2};
    assert.deepEqual(await due(),expected);
    assert.deepEqual(await purge(),expected);
    for (const [table,column] of [['sanctions','member_id'],['appeals','member_id'],['visits','member_id']]) {
      assert.equal(await count(table,column+'=$1',[leaver]),0,table);
      assert.ok(await count(table,column+'=$1',[recent])>0,table);
      assert.ok(await count(table,column+'=$1',[writer])>0,table);
    }
    assert.equal(await count('revisit_decisions'),2);
    // 신고는 처리 완료 기준을 따로 따르고, 접근 차단 표시는 계속 남는다.
    assert.equal(await count('reports'),3);
    assert.equal(await count('withdrawals'),2);
    await db.query("update admin_audit set recorded_at=now()-interval '2 years'");
    // 떠난 회원의 신고만 지운다. 나머지 두 건은 이의 신청이 결정되지 않았다.
    assert.deepEqual(await purge(),{...none,reports:1,audits:1});
  }));
});
