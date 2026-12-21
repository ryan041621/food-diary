import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';

const sqlFile = path => readFile(new URL('../'+path, import.meta.url), 'utf8');
const key = label => (label+'-'+crypto.randomUUID()).slice(0,40);

test('QA-105 read-only check separates withdrawn staff from missing report audit versions', async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar','rollout','phase2','photo-pilot','diary-update','review-tags'])
    await db.exec(await sqlFile('db/'+name+'.sql'));

  const one = async (sql, args=[]) => Object.values((await db.query(sql,args)).rows[0])[0];
  const check = await sqlFile('scripts/check_admin_audit.sql');
  const counts = async () => Object.fromEntries((await db.query(check)).rows.map(r => [r.check,Number(r.total)]));
  const clean = {withdrawn_staff:0,reports_missing_audit:0,missing_audit_versions:0,audit_beyond_report:0};
  const expect = async (partial) => {
    const got = await counts();
    for (const [name,value] of Object.entries({...clean,...partial})) assert.equal(got[name],value,name);
    return got;
  };
  const as = async (member, fn) => {
    await one("select set_config('test.subject',$1,false)",[member]);
    await db.exec('set role authenticated');
    try { return await fn(); } finally { await db.exec('reset role'); }
  };

  // Empty install: all counters present and zero.
  assert.deepEqual(await expect({}), {...clean,withdrawn_actor_audit:0,staff:0,audited_reports:0});

  const member = name => one('insert into members(nickname,profile_completed) values($1,true) returning id',[name]);
  const writer = await member('writer'), reporter = await member('reporter'), mod = await member('moderator'), reader = await member('auditor');
  await db.query("insert into staff values($1,'moderator'),($2,'auditor')",[mod,reader]);
  const store = await one("insert into stores(name,address,origin) values('Cafe','Street','admin_observed') returning id");
  const menu = await one("insert into menus(store_id,name) values($1,'Tea') returning id",[store]);
  const visit = await one('insert into visits(member_id,store_id,recorded_date,activity_date) values($1,$2,current_date,current_date) returning id',[writer,store]);
  const asset = await one("insert into food_assets(member_id,storage_key,sha256) values($1,'food/x/y.png',repeat('a',64)) returning id",[writer]);
  const review = await one(`insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,body,visibility)
    values($1,$2,$3,$4,$5,5,'public body','public') returning id`,[writer,store,visit,menu,asset]);
  const report = async () => one("insert into reports(reporter,entity_type,entity_id,reason,request_key) values($1,'review',$2,'check',$3) returning id",[reporter,review,key('report')]);
  const hidden = await report(), dismissed = await report(), pending = await report();
  const moderate = (id,action,version,actor=mod) => as(actor,() => one('select public.food_diary_moderate($1,$2,$3,$4,$5)',[id,action,'reviewed',version,key(action)]));

  // Real RPC flow: hide then restore (versions 2 and 3), dismiss (version 2), one pending report.
  assert.equal((await moderate(hidden,'hide',1)).version,2);
  assert.equal((await moderate(hidden,'restore',2)).version,3);
  assert.equal((await moderate(dismissed,'dismiss',1)).version,2);
  await assert.rejects(moderate(pending,'dismiss',1,reader),{code:'PT403'});
  await expect({staff:2,audited_reports:2});

  await t.test('members and staff cannot run the check', async () => {
    for (const role of ['anon','authenticated']) {
      await db.exec('set role '+role);
      try { await assert.rejects(counts(),{code:'42501'}); } finally { await db.exec('reset role'); }
    }
  });

  await t.test('withdrawal removes the role and keeps the audit actor', async () => {
    const session = async sid => {
      await one("select set_config('test.subject',$1,false)",[mod]);
      await one("select set_config('request.jwt.claims',$1,false)",[JSON.stringify({
        session_id:sid,amr:[{method:'password',timestamp:Math.floor(Date.now()/1000)}]})]);
    };
    await db.exec('set role authenticated');
    try {
      await session('old');
      const {challenge} = await one('select public.food_diary_begin_withdrawal()');
      await session('fresh');
      assert.deepEqual(await one('select public.food_diary_withdraw($1)',[challenge]),{status:'processing'});
    } finally { await db.exec('reset role'); }
    await expect({withdrawn_actor_audit:3,staff:1,audited_reports:2});
    // A withdrawn session cannot act even if a role row came back.
    await db.query("insert into staff values($1,'moderator')",[mod]);
    await expect({withdrawn_staff:1,withdrawn_actor_audit:3,staff:2});
    await db.exec('set role authenticated');
    try {
      await assert.rejects(one('select public.food_diary_moderate($1,$2,$3,$4,$5)',[pending,'dismiss','x',1,key('late')]),{code:'PT401'});
    } finally { await db.exec('reset role'); }
    await db.query('delete from staff where member_id=$1',[mod]);
    await expect({withdrawn_actor_audit:3,staff:1});
  });

  await t.test('missing or extra audit versions are counted per report', async () => {
    const simulate = async (sql,args,expected) => {
      await db.exec('begin');
      try { await db.query(sql,args); await expect(expected); } finally { await db.exec('rollback'); }
    };
    await simulate('delete from admin_audit where report_id=$1 and version=2',[hidden],
      {reports_missing_audit:1,missing_audit_versions:1,withdrawn_actor_audit:2,staff:1,audited_reports:2});
    await simulate('delete from admin_audit where report_id=$1',[hidden],
      {reports_missing_audit:1,missing_audit_versions:2,withdrawn_actor_audit:1,staff:1,audited_reports:1});
    await simulate('update reports set version=3 where id=$1',[pending],
      {reports_missing_audit:1,missing_audit_versions:2,withdrawn_actor_audit:3,staff:1});
    await simulate('update reports set version=2 where id=$1',[hidden],
      {audit_beyond_report:1,withdrawn_actor_audit:3,staff:1});
    await expect({withdrawn_actor_audit:3,staff:1,audited_reports:2});
  });

  await t.test('output has no identifiers or reasons', async () => {
    const rows = (await db.query(check)).rows;
    assert.deepEqual(rows.map(r => Object.keys(r)),rows.map(() => ['check','total']));
    const text = JSON.stringify(rows);
    for (const secret of [mod,reader,writer,reporter,hidden,dismissed,pending,'reviewed','public body']) assert.ok(!text.includes(secret));
  });
});
