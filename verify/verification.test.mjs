import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {createHmac} from 'node:crypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test('GPS verifies fresh owned photos once and preserves unverified records', async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar']) {
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  }
  await db.exec(await pendingSql());
  const one=async(sql,args=[])=>Object.values((await db.query(sql,args)).rows[0])[0];
  const actor=await one("insert into members(nickname) values('tester') returning id");
  const store=await one("insert into stores(name,address,origin) values('cafe','Seoul','admin_observed') returning id");
  const menu=await one("insert into menus(store_id,name) values($1,'rice') returning id",[store]);
  const secret='c'.repeat(64);
  await db.query('insert into photo_signing(secret) values($1)',[secret]);
  const subject=id=>one("select set_config('test.subject',$1,false)",[id]);
  await subject(actor);
  const issue=(visit,key)=>one('select public.food_diary_capture($1,$2)',[visit,key]);
  const create=()=>one("select (public.food_diary_create_visit($1,(now() at time zone 'Asia/Seoul')::date,1000,$2))->>'id'",[store,crypto.randomUUID()]);
  await assert.rejects(issue(await create(),crypto.randomUUID()),{code:'PT409'});
  await db.query('insert into store_locations values($1,37,127)',[store]);
  await db.exec('set role authenticated');
  const attempt=async (lat,accuracy,offset,expected)=>{
    const visit=await create(), key=crypto.randomUUID(),photo=crypto.randomUUID();
    const ticket=await issue(visit,key);
    assert.deepEqual(await issue(visit,key),ticket);
    const hash=crypto.randomUUID().replaceAll('-','').repeat(2);
    const sign=value=>createHmac('sha256',secret).update(value).digest('hex');
    await one("select public.food_diary_save_review($1,$2,$3,$4,$5,5,null,'private',$6)",
      [visit,menu,photo,hash,sign([actor,photo,hash].join(':')),key]);
    const timestamp=Number(await one('select ceil(extract(epoch from now())*1000)::bigint'))+offset;
    const verify=(request=key,proof=sign(['capture',actor,photo,timestamp].join(':')))=>
      one('select public.food_diary_verify($1,$2,$3,$4,$5,$6,$7,127,$8)',
        [visit,request,ticket.token,photo,timestamp,proof,lat,accuracy]);
    await subject(crypto.randomUUID());
    await assert.rejects(verify(),{code:'PT404'});
    await subject(actor);
    await assert.rejects(verify(key,'invalid'),{code:'PT403'});
    assert.equal((await verify()).verification,expected);
    assert.equal((await verify()).verification,expected);
    await assert.rejects(verify(crypto.randomUUID()),{code:'PT409'});
    return visit;
  };
  await attempt(37,51,0,'general');
  await attempt(37.001,5,0,'general');
  await attempt(37,5,-600000,'general');
  await attempt(37.0008,50,0,'verified');
  const pending=await attempt(37,1,0,'pending');
  await db.exec('reset role');
  assert.equal(await one("select count(*)::int from visit_xp_ledger where event_type='gps_bonus'"),1);
  assert.equal(await one("select sum(delta)::int from visit_xp_ledger"),210);
  assert.equal(await one("select sum(xp)::int from record_mission_credits where mission='daily_verify'"),10);

  const decide=(yes=true)=>one("select public.food_diary_decide_revisit($1,$2,'independent evidence')",[pending,yes]);
  await assert.rejects(decide(),{code:'PT403'});
  const mod=await one("insert into members(nickname) values('mod') returning id");
  await db.query("insert into staff values($1,'moderator'),($2,'moderator')",[actor,mod]);
  await db.exec('set role authenticated');
  await assert.rejects(decide(),{code:'PT403'});
  await subject(mod);
  assert.equal((await decide()).verification,'verified');
  assert.equal((await decide()).verification,'verified');
  await assert.rejects(decide(false),{code:'PT409'});
  await db.exec('reset role');
  assert.equal(await one('select sum(delta)::int from visit_xp_ledger'),220);
  assert.equal(await one('select count(*)::int from revisit_decisions'),1);
});
