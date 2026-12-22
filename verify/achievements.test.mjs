import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test("store exploration, specialties and approved contributions are distinct and retry safe", async t => {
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
  const subject=id=>one("select set_config('test.subject',$1,false)",[id]);
  await subject(actor);
  const progress=()=>one('select public.food_diary_progress()');
  const credit=()=>one("select food_diary.credit_record_missions($1,'2024-01-07')",[actor]);
  const counts=async day=>(await db.query("select code,progress from food_diary.exploration_missions($1,$2) where code like '%stores' order by code",[actor,day])).rows.map(r=>r.progress);
  const place=async n=>{
    const store=await one("insert into stores(name,address,origin) values($1,'street','admin_observed') returning id",['shop'+n]);
    const menu=await one("insert into menus(store_id,name,specialty) values($1,$2,'냉면') returning id",[store,'냉면'+n]);
    return {store,menu};
  };
  const visit=async ({store,menu},status='verified')=>{
    const id=await one("insert into visits(member_id,store_id,recorded_date,activity_date,verification) values($1,$2,'2023-12-01','2024-01-07',$3) returning id",[actor,store,status]);
    const review=async date=>{
      const photo=await one("insert into food_assets(member_id,storage_key,sha256) values($1,gen_random_uuid(),repeat(replace(gen_random_uuid()::text,'-',''),2)) returning id",[actor]);
      return one("insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,visibility,created_at) values($1,$2,$3,$4,$5,4,'private',$6) returning id",
        [actor,store,id,menu,photo,date]);
    };
    await review('2024-01-07 23:59+09');
    return {id,review};
  };
  const first=await place(1);
  const original=await visit(first);
  await original.review('2024-01-08 00:00+09');
  await visit(first);
  await visit(await place(2));
  assert.deepEqual(await counts('2024-01-07'),[2,2]);
  assert.deepEqual(await counts('2024-01-08'),[2,0]);
  assert.equal(await credit(),10);
  const third=await visit(await place(3),'general');
  assert.equal(await credit(),50);
  assert.equal(await credit(),0);
  assert.deepEqual((await progress()).specialties,[{name:'냉면',current:2,target:3,version:1}]);
  assert.equal((await progress()).title,null);
  await db.query("update visits set verification='verified' where id=$1",[third.id]);
  assert.equal((await progress()).title,'냉면 전문가');
  assert.deepEqual((await progress()).badges,['첫 음식 기록','한 주 식당 3곳','냉면 전문가']);
  await db.query('update reviews set hidden_at=now() where visit_id=$1',[third.id]);
  assert.equal((await progress()).title,null);
  await db.query('update reviews set hidden_at=null where visit_id=$1',[third.id]);
  for(let n=4;n<=10;n++)await visit(await place(n),'general');
  assert.equal(await credit(),300);
  assert.equal(await credit(),0);
  assert.deepEqual(await counts('2024-02-01'),[0,0]);
  assert.equal((await progress()).xp,360);
  const propose=async (name,approve,price=3000)=>{
    const id=await one("insert into menu_candidates(store_id,contributor_id,name,price_krw) values($1,$2,$3,$4) returning id",[first.store,actor,name,price]);
    const decide=()=>one('select food_diary.review_menu_candidate($1,$2)',[id,approve]);
    assert.equal(await decide(),await decide());
  };
  await propose('reject',false);
  for(let i=1;i<=9;i++)await propose('meal'+i,true);
  await propose('meal1',true);
  assert.equal((await progress()).contributionXp,50);
  assert.equal((await progress()).xp,410);
  await propose('meal10',true);
  await propose('meal11',true);
  assert.equal((await progress()).xp,710);
  assert.equal((await progress()).badges.filter(x=>x==='메뉴 기여자').length,1);
  for(const price of [3000,3100,3100,3200,3300,3400])await propose('meal1',true,price);
  assert.equal((await progress()).contributionXp,80);
  const nextDay=await one("select gen_random_uuid()");
  const award=(id,kind,time)=>one('select food_diary.credit_change($1,$2,$3,$4)',[actor,id,kind,time]);
  for(const kind of ['board','store','vote']){
    for(let i=0;i<6;i++)await award(crypto.randomUUID(),kind,'2024-01-01 14:59Z');
  }
  assert.equal((await progress()).contributionXp,265);
  await award(nextDay,'store','2024-01-01 15:00Z');
  await award(nextDay,'board','2024-01-01 15:00Z');
  assert.equal((await progress()).contributionXp,315);
  // Simulate a future release increasing the daily reward. Prior recipients
  // retain their original amount, badge and version through retries.
  const growth=await readFile(new URL('../db/growth.sql',import.meta.url),'utf8');
  const daily=async()=> (await progress()).missions.find(m=>m.name==='오늘 음식 기록');
  await db.exec(`insert into food_diary.record_mission_credits(member_id,mission,period_start,rule_version,xp)
    values(auth.uid(),'daily_record',(now() at time zone 'Asia/Seoul')::date,1,10)`);
  const before=await daily();
  assert.equal(before.version,1);
  await db.exec(growth.replace("today,1,10,1)","today,1,25,2)"));
  assert.deepEqual(await daily(),before);
  assert.equal(await credit(),0);
  const newcomer=await one("insert into members(nickname) values('newcomer') returning id");
  await subject(newcomer);
  assert.equal((await daily()).rewardXp,25);
  assert.equal((await daily()).version,2);
  await db.exec(`insert into food_diary.record_mission_credits(member_id,mission,period_start,rule_version,xp)
    values(auth.uid(),'daily_record',(now() at time zone 'Asia/Seoul')::date,2,25)`);
  await db.exec(growth);
  assert.equal((await daily()).rewardXp,25);
  assert.equal((await progress()).xp,25);
  assert.deepEqual((await progress()).badges,['첫 음식 기록']);
  await db.exec('set role authenticated');
  await assert.rejects(credit(),{code:'42501'});
  await assert.rejects(award(crypto.randomUUID(),'store','2024-01-01 15:00Z'),{code:'42501'});
  await subject(crypto.randomUUID());
  assert.deepEqual((await progress()).specialties,[]);
  assert.equal((await progress()).xp,0);
});
