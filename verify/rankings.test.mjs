import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test("regional ranking snapshots, privacy, shared ranks and KST settlement", async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar']) {
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  }
  await db.exec(await pendingSql());
  const one=async(sql,args=[])=>Object.values((await db.query(sql,args)).rows[0])[0];
  const area=(name,level,parent=null)=>one('insert into regions(name,depth,parent_id) values($1,$2,$3) returning id',[name,level,parent]);
  const province=await area('서울',1),district=await area('중구',2,province),town=await area('명동',3,district);
  const other=await area('신당동',3,district);
  const store=await one("insert into stores(name,address,origin,region_id) values('cafe','street','admin_observed',$1) returning id",[town]);
  const menu=await one("insert into menus(store_id,name) values($1,'rice') returning id",[store]);
  const member=name=>one('insert into members(nickname,profile_completed,region_id) values($1,true,$2) returning id',[name,other]);
  const a=await member('A'),b=await member('B'),c=await member('C');
  const today=await one("select (now() at time zone 'Asia/Seoul')::date::text");
  const visit=async (actor,date=today,status='verified')=>{
    const id=await one('insert into visits(member_id,store_id,recorded_date,activity_date,verification) values($1,$2,$3,$3,$4) returning id',[actor,store,date,status]);
    await review(actor,id);
    await db.query('select food_diary.award_visit_xp($1,$2)',[id,actor]);
    return id;
  };
  async function review(actor,id,visibility='public'){
    const photo=await one("insert into food_assets(member_id,storage_key,sha256) values($1,gen_random_uuid(),replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','')) returning id",[actor]);
    await db.query('insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,visibility) values($1,$2,$3,$4,$5,5,$6)',[actor,store,id,menu,photo,visibility]);
  }
  const board=(region=null,period='week',day=null)=>one('select public.food_diary_rankings($1,$2,$3)',[period,region,day]);
  const scores=async (...args)=>(await board(...args)).entries.map(r=>[r.rank,r.xp]);
  const first=await visit(a);
  await review(a,first);
  await visit(a);
  await visit(b);
  await visit(b);
  await visit(c);
  await visit(c,today,'general');
  const hidden=await visit(c);
  await db.query('update reviews set hidden_at=now() where visit_id=$1',[hidden]);
  await db.query('update stores set region_id=$1',[other]);
  await one("select set_config('test.subject','',false)");
  await db.exec('set role anon');
  for(const region of [null,province,district,town])
    assert.deepEqual(await scores(region),[[1,100],[1,100],[3,50]]);
  assert.deepEqual(await scores(other),[]);
  assert.equal((await one('select public.food_diary_regions(null)')).items[0].id,province);
  await assert.rejects(board(crypto.randomUUID()),{code:'PT404'});
  await assert.rejects(board(null,'year'),{code:'PT400'});
  await db.exec('set role authenticated');
  await one("select set_config('test.subject',$1,false)",[c]);
  assert.deepEqual((await one('select public.food_diary_progress()')).weeklyRank,{rank:3,name:'명동',regionId:town});
  await one('select public.food_diary_block($1,true)',[a]);
  assert.deepEqual(await scores(),[[1,100],[3,50]]);
  await one('select public.food_diary_block($1,false)',[a]);
  await db.exec('reset role');
  const report=await one("insert into reports(reporter,entity_type,entity_id,reason,request_key) select $1,'review',id,'test',gen_random_uuid() from reviews where visit_id=$2 limit 1 returning id",[c,first]);
  await db.query("insert into sanctions(report_id,member_id,kind,reason,visit_id,xp) values($1,$2,'revoke_xp','test',$3,50)",[report,a,first]);
  assert.deepEqual(await scores(),[[1,100],[2,50],[2,50]]);
  await db.query('update sanctions set overturned_at=now() where report_id=$1',[report]);
  assert.deepEqual(await scores(),[[1,100],[1,100],[3,50]]);
  await db.query("update reviews set visibility='private' where visit_id=$1",[first]);
  assert.deepEqual(await scores(null,'month'),[[1,100],[2,50],[2,50]]);
  const past=await visit(a,'2024-02-29');
  assert.equal((await board(null,'month','2024-02-29')).settlement,'final');
  assert.deepEqual(await scores(null,'month','2024-02-29'),[]);
  await db.query("update visit_xp_ledger set created_at='2024-03-02 23:59:59+09' where visit_id=$1",[past]);
  await db.query("update reviews set public_since='2024-03-02 23:59:59+09' where visit_id=$1",[past]);
  assert.deepEqual(await scores(other,'month','2024-02-29'),[[1,50]]);
  assert.deepEqual(await scores(other,'week','2024-03-03'),[[1,50]]);
  assert.deepEqual(await scores(other,'week','2024-03-04'),[]);
  await db.query("update reviews set public_since='2024-03-03 00:00+09' where visit_id=$1",[past]);
  assert.deepEqual(await scores(other,'month','2024-02-29'),[]);
  assert.deepEqual(await scores(other,'all'),[[1,50]]);
  await db.query('update reviews set deleted_at=now() where visit_id=$1',[past]);
  assert.deepEqual(await scores(other,'all'),[]);
});
