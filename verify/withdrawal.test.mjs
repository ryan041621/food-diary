import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test("withdrawal requires fresh authentication and blocks lingering sessions", async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar']) {
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  }
  await db.exec(await pendingSql());
  const one=async(sql,args=[])=>Object.values((await db.query(sql,args)).rows[0])[0];
  const member=name=>one('insert into members(nickname,profile_completed) values($1,true) returning id',[name]);
  const owner=await member('Owner'),other=await member('Other');
  const store=await one("insert into stores(name,address,origin) values('Cafe','Street','admin_observed') returning id");
  const menu=await one("insert into menus(store_id,name) values($1,'Tea') returning id",[store]);
  const visit=actor=>one("insert into visits(member_id,store_id,recorded_date,activity_date,paid_krw) values($1,$2,current_date,current_date,9000) returning id",[actor,store]);
  const first=await visit(owner),untouched=await visit(other);
  const food=await one("insert into food_assets(member_id,storage_key,sha256) values($1,'secret',repeat('c',64)) returning id",[owner]);
  const review=await one("insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,visibility) values($1,$2,$3,$4,$5,5,'public') returning id",[owner,store,first,menu,food]);
  await db.query("select food_diary.award_visit_xp($1,$2)",[first,owner]);
  await db.query("insert into receipts(member_id,id,visit_id) values($1,gen_random_uuid(),$2)",[owner,first]);
  await db.query("insert into follows values($1,$2),($2,$1)",[owner,other]);
  await db.query("insert into comments(member_id,review_id,body,request_key) values($1,$2,'comment','test')",[other,review]);
  await db.query("insert into staff values($1,'moderator')",[owner]);
  const session=async(actor,sid,age=0,method='password')=>{
    await one("select set_config('test.subject',$1,false)",[actor]);
    await one("select set_config('request.jwt.claims',$1,false)",[JSON.stringify({session_id:sid,amr:[{method,timestamp:Math.floor(Date.now()/1000)-age}]})]);
  };
  const start=()=>one('select public.food_diary_begin_withdrawal()');
  const confirm=token=>one('select public.food_diary_withdraw($1)',[token]);
  const profile=()=>one('select public.food_diary_profile()');
  const upload=()=>one('select public.food_diary_upload_actor()');
  await db.exec('set role anon');
  await assert.rejects(start(),{code:'42501'});
  await db.exec('set role authenticated');
  await session(owner,'old');
  assert.equal((await upload()).id,owner);
  const {challenge}=await start();
  assert.equal((await start()).challenge,challenge);
  await assert.rejects(confirm(challenge),{code:'PT403'});
  await session(other,'new');
  await assert.rejects(confirm(challenge),{code:'PT403'});
  await session(owner,'new',600);
  await assert.rejects(confirm(challenge),{code:'PT403'});
  await session(owner,'new',0,'token_refresh');
  await assert.rejects(confirm(challenge),{code:'PT403'});
  await session(owner,'new');
  await assert.rejects(confirm(crypto.randomUUID()),{code:'PT403'});
  assert.equal((await profile()).nickname,'Owner');
  assert.deepEqual(await confirm(challenge),{status:'processing'});
  assert.deepEqual(await confirm(challenge),{status:'processing'});
  await session(owner,'old');
  for(const attempt of [start,profile,upload,()=>one("select public.food_diary_put_profile('Again',null,null,null)"),
      ()=>one('select public.food_diary_create_visit($1,current_date,10,$2)',[store,crypto.randomUUID()])])
    await assert.rejects(attempt(),{code:'PT401'});
  await assert.rejects(db.query('select * from food_diary.withdrawals'),{code:'42501'});
  await session(other,'new');
  assert.equal((await profile()).nickname,'Other');
  assert.equal((await one('select public.food_diary_visit($1)',[untouched])).paidKrw,9000);
  assert.equal(await one('select public.food_diary_photo_owner($1)',[food]),null);
  assert.deepEqual((await one('select public.food_diary_feed(null,null,null,null)')).items,[]);
  await db.exec('reset role');
  for(const table of ['staff','reviews','food_assets','comments','receipts','follows','withdrawal_challenges','visit_xp_slots','visit_xp_ledger'])
    assert.equal(await one('select count(*)::int from food_diary.'+table),0,table);
  assert.equal(await one('select count(*)::int from visits where member_id=$1',[owner]),0);
  assert.equal(await one('select count(*)::int from withdrawals'),1);
  await db.exec(await pendingSql());
  await session(owner,'old');
  await assert.rejects(profile(),{code:'PT401'});
});
