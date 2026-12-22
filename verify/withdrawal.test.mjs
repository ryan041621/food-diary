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
  for(const name of ['phase2','photo-pilot','diary-update','review-tags']){
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  }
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
  await db.query("update visits set private_note='fixture-note' where id=$1",[first]);
  await db.query("insert into saved_stores(member_id,store_id,note) values($1,$2,'fixture-note')",[owner,store]);
  await db.query("insert into monthly_budgets(member_id,month_key,amount) values($1,'2026-01',12000)",[owner]);
  await db.query("insert into pilot_objects(path,owner_id,photo_id,kind,pixels,digest) values('fixture',$1,$2,'food',decode('00','hex'),'sample')",[owner,food]);
  await db.query("insert into review_requests values($1,'fixture','[]','{}',array['친절해요'])",[owner]);
  const beforeWithdrawal=await db.dumpDataDir('none');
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
  await t.test('QA-104 stale snapshot is excluded and fresh restore preserves withdrawal and peer data',async()=>{
    // Keep confirmed withdrawals separate from the backup under inspection.
    const confirmed=(await db.query('select member_id from withdrawals')).rows.map(r=>r.member_id);
    assert.deepEqual(confirmed,[owner]);
    const current=await db.dumpDataDir('none');
    for(const blob of [beforeWithdrawal,current]){
      const copy=new PGlite({extensions:{pgcrypto},loadDataDir:blob});
      try{
        const read=async(sql,params=[])=>Object.values((await copy.query(sql,params)).rows[0])[0];
        const missing=await read(`select count(*)::int from unnest($1::uuid[]) as expected(id)
          where not exists(select from food_diary.withdrawals w where w.member_id=expected.id)`,[confirmed]);
        if(blob===beforeWithdrawal){
          assert.equal(missing,1);
          continue;
        }
        assert.equal(missing,0);
        for(const table of ['visits','staff','saved_stores','monthly_budgets','review_requests','receipts','reviews','food_assets']){
          assert.equal(await read('select count(*)::int from food_diary.'+table+' where member_id=$1',[owner]),0,table);
        }
        assert.equal(await read('select count(*)::int from food_diary.pilot_objects where owner_id=$1',[owner]),0);
        await copy.exec('set role authenticated');
        const asMember=user=>read("select set_config('test.subject',$1,false)",[user]);
        await asMember(owner);
        await assert.rejects(read('select public.food_diary_profile()'),{code:'PT401'});
        await asMember(other);
        assert.equal(await read('select public.food_diary_visit($1)',[first]),null);
        assert.equal((await read('select public.food_diary_visit($1)',[untouched])).paidKrw,9000);
        assert.deepEqual((await read('select public.food_diary_feed(null,null,null,null)')).items,[]);
      }finally{await copy.close();}
    }
  });
  await db.exec(await pendingSql());
  await session(owner,'old');
  await assert.rejects(profile(),{code:'PT401'});
});
