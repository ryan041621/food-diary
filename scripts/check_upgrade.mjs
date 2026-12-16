// Offline rehearsal from the menu-price release. Requires its Git history.
import {execFileSync} from 'node:child_process';
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import assert from 'node:assert/strict';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {migrationBundle} from './pending_sql.mjs';

const base='401634d56ddef18c45c6adaaf0605968fbdb7dff';
const root=new URL('../',import.meta.url);
const sql=await readFile(new URL('db/rollout.sql',root),'utf8');
const {digest,sql:expected}=await migrationBundle();
assert.ok(sql.trim()===expected);
const db=new PGlite({extensions:{pgcrypto}});
const one=async(query,args=[])=>Object.values((await db.query(query,args)).rows[0])[0];
const actor=randomUUID(),other=randomUUID(),key=randomUUID();
const login=id=>one("select set_config('test.subject',$1,false)",[id]);
try{
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for(const file of ['core','supabase-visits','register-store','menu-candidates']){
    await db.exec(execFileSync('git',['show',base+':db/'+file+'.sql'],{cwd:fileURLToPath(root),encoding:'utf8'}));
  }
  await db.exec('reset search_path; set role authenticated');
  await login(actor);
  const cafe=await one("select public.food_diary_register_store('테스트 식당','서울')");
  const save=amount=>one("select public.food_diary_create_visit($1,'2026-12-11',$2,$3)",[cafe.id,amount,key]);
  const original=await save(1000);
  const detail=()=>one('select public.food_diary_visit($1)',[original.id]);
  const propose=(name,price)=>one('select public.food_diary_propose_menu_price($1,$2,$3,$4)',[cafe.id,name,price,randomUUID()]);
  const approved=(await propose('김밥',3000)).submitted[0].id;
  await db.exec('reset role');
  const menu=await one('select food_diary.review_menu_candidate($1,true)',[approved]);
  await db.exec('set role authenticated');
  const pending=(await propose('라면',4000)).submitted[0].id;
  await login(other);
  const second=await save(2000);
  assert.notEqual(original.id,second.id);
  await db.exec('reset role');
  // Fail the final step and ensure no partial schema or data changes persist.
  await assert.rejects(db.exec(sql.replace(/commit;\s*$/,'select 1/0; commit;')),{code:'22012'});
  await db.exec('rollback');
  assert.equal(await one("select to_regprocedure('public.food_diary_bundle_id()')"),null);
  await db.exec('set role authenticated');
  await login(actor);
  assert.deepEqual(await detail(),original);
  console.log('PASS · late failure rolled back, previous visit RPC intact');
  for(let pass=1;pass<=2;pass++){
    await db.exec('reset role');
    await db.exec(sql);
    await db.exec(await readFile(new URL('db/nearby.sql',root),'utf8'));
    await db.exec('set role anon');
    assert.deepEqual(await one('select public.food_diary_map_stores()'),{stores:[],truncated:false});
    assert.equal(await one('select public.food_diary_bundle_id()'),digest);
    await assert.rejects(detail(),{code:'42501'});
    await db.exec('reset role; set role authenticated');
    await login(actor);
    const profile=await one('select public.food_diary_profile()');
    if(pass===1){
      assert.equal(profile.needsNickname,true);
      assert.equal((await one("select public.food_diary_put_profile('기록자',null,null,null)")).id,actor);
    }else assert.equal(profile.nickname,'기록자');
    const current=await detail();
    for(const [field,value] of Object.entries(original))assert.deepEqual(current[field],value,field);
    assert.equal((await save(1000)).id,original.id);
    await assert.rejects(save(999),{code:'PT409'});
    const calendar=()=>one("select public.food_diary_calendar('2026-12')");
    assert.deepEqual((await calendar()).items.map(v=>[v.id,v.paidKrw]),[[original.id,1000]]);
    const catalog=await one('select public.food_diary_store_menus($1)',[cafe.id]);
    assert.equal(catalog.menus[0].id,menu);
    assert.equal(catalog.menus[0].prices[0].krw,3000);
    assert.equal(catalog.submitted[0].id,pending);
    assert.equal((await one('select public.food_diary_progress()')).xp,0);
    await login(other);
    assert.equal(await detail(),null);
    assert.deepEqual((await calendar()).items.map(v=>[v.id,v.paidKrw]),[[second.id,2000]]);
    console.log('PASS · upgrade '+pass+' · account isolation, visits, prices, pending menu, profile and XP');
  }
}finally{await db.close();}
