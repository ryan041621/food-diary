import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

import { crc32, deflateSync } from 'node:zlib';

function png(pixel, metadata = false,width=1,height=1,color=6) {
  function block(type, data) {
    const out = Buffer.alloc(12 + data.length);
    out.writeUInt32BE(data.length);
    out.write(type, 4);
    out.set(data, 8);
    out.writeUInt32BE(crc32(out.subarray(4,-4)), out.length-4);
    return out;
  }
  const header=Buffer.from('00000001000000010806000000','hex');
  header[9]=color;
  header.writeUInt32BE(width,0);
  header.writeUInt32BE(height,4);
  return Buffer.concat([
    Buffer.from('89504e470d0a1a0a','hex'),
    block('IHDR', header),
    ...(metadata ? [block('eXIf',Buffer.from('private-location'))] : []),
    block('IDAT',deflateSync(Buffer.from(pixel))),
    block('IEND',Buffer.alloc(0)),
  ]);
}
import {createHash} from 'node:crypto';
import {Miniflare} from 'miniflare';
test('photo trial through Worker and database with separate members and public reader',async t=>{
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar']) {
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  }
  const file=name=>readFile(new URL('../'+name,import.meta.url),'utf8');
  await db.exec(await pendingSql());
  await db.exec(await file('db/phase2.sql'));
  const token=crypto.randomUUID().replaceAll('-','').repeat(2);
  const sql=(await file('db/photo-pilot.sql')).replace(/[a-f0-9]{64}/,createHash('sha256').update(token).digest('hex'));

  const one=async(q,p=[])=>Object.values((await db.query(q,p)).rows[0])[0];
  const a=crypto.randomUUID(),b=crypto.randomUUID();
  await db.query("insert into members(id,nickname,profile_completed) values($1,'a',true),($2,'b',true)",[a,b]);
  await one("select set_config('test.subject',$1,false)",[a]);
  const store=await one("select public.food_diary_register_store('Cafe','Seoul')");
  const menu=await one("insert into menus(store_id,name) values($1,'Soup') returning id",[store.id]);
  const visit=await one("select public.food_diary_create_visit($1,(now() at time zone 'Asia/Seoul')::date,15000,$2)",[store.id,crypto.randomUUID()]);
  const worker=new Miniflare({
    compatibilityDate:'2026-07-30',
    modules:await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','photo-cleanup.mjs','visit-check.html'].map(async path =>
      ({path,type:path.endsWith('.html')?'Text':'ESModule',contents:await file('worker/'+path)}))),
    bindings:{DIARY_PILOT_TOKEN:token,SUPABASE_URL:'https://project.example',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test'},
    outboundService:async req=>{
      const actor=req.headers.get('authorization')?.slice(7)??'';
      if(req.url.endsWith('/auth/v1/user'))return Response.json({id:actor});
      const name=new URL(req.url).pathname.split('/').at(-1);
      assert.match(name,/^food_diary_[a-z_]+$/);
      const data=await req.json();
      const args=Object.keys(data).map((k,i)=>k+'=> $'+(i+1));
      const vals=Object.entries(data).map(([k,v])=>['patch_input','boards_input'].includes(k)?JSON.stringify(v):v);
      await db.exec(actor?'set role authenticated':'set role anon');
      try{
        await one("select set_config('test.subject',$1,false)",[actor]);
        await one("select set_config('request.headers',$1,false)",[JSON.stringify({'x-diary-pilot':req.headers.get('x-diary-pilot')})]);
        return Response.json((await one('select public.'+name+'('+args.join(',')+')',vals))??null);
      }catch(e){
        if(!e.code?.startsWith('PT') && e.code!=='42883')console.error(name,e.code);
        return new Response(null,{status:e.code?.startsWith('PT')?Number(e.code.slice(2)):500});
      }finally{await db.exec('reset role');}
    }
  });
  t.after(()=>worker.dispose());
  const call=(path,method='GET',data,user=a,headers={})=>worker.dispatchFetch('http://localhost/v1/'+path,{
    method,body:Buffer.isBuffer(data)?data:JSON.stringify(data),headers:{
      ...(user?{authorization:'Bearer '+user}:{}),'content-type':Buffer.isBuffer(data)?'image/png':'application/json',
      'idempotency-key':crypto.randomUUID(),...headers}});
  const month='2024-02';
  const calendar=async user=>(await call('visits?month='+month,'GET',undefined,user)).json();
  assert.equal((await calendar(a)).budget,undefined);
  const budgetSql=await file('db/monthly-budget.sql');
  await db.exec(budgetSql);await db.exec(budgetSql);
  const setBudget=(amount,version,user=a,period=month)=>call('me/budget','PUT',{amount,version,month:period},user);
  assert.equal((await setBudget(100,0,null)).status,401);
  for(const bad of [0,-5,1.1,1000000000,'10',undefined])
    assert.equal((await setBudget(bad,0)).status,400);
  assert.equal((await setBudget(1,0,a,'9999-01')).status,400);
  for(let i=0;i<2;i++)
    assert.deepEqual(await (await setBudget(300000,0)).json(),{amount:300000,version:1});
  assert.deepEqual((await calendar(a)).budget,{amount:300000,version:1});
  assert.deepEqual((await calendar(b)).budget,{amount:null,version:0});
  assert.equal((await setBudget(350000,0)).status,409);
  assert.equal((await setBudget(200000,0,a,'2024-01')).status,200);
  assert.deepEqual(await (await setBudget(null,1)).json(),{amount:null,version:2});
  assert.equal((await setBudget(300000,0)).status,409);
  assert.equal((await calendar(a)).budget.amount,null);
  const pending=await (await worker.dispatchFetch('http://localhost/visit-check/config')).json();
  assert.equal(pending.reviewsEnabled,false);
  assert.ok(!JSON.stringify(pending).includes(token));
  await db.exec(sql);await db.exec(sql);
  await db.exec("reset request.headers; set role anon");
  await assert.rejects(one("select public.food_diary_pilot_object('ready',null,null,null)"),{code:'PT403'});
  await assert.rejects(one("select count(*) from food_diary.pilot_objects"),{code:'42501'});
  await db.exec('reset role');
  const config=await (await worker.dispatchFetch('http://localhost/visit-check/config')).json();
  assert.equal(config.photoPilot,true);assert.equal(config.reviewsEnabled,true);
  assert.ok(!JSON.stringify(config).includes(token));
  const base='visits/'+visit.id;
  const availability=async()=> (await call(base+'/reviews')).json();
  assert.equal((await availability()).gpsStatus,undefined);
  const gps=await file('db/gps-pilot.sql');
  const bundle=await file('db/gps-and-budget.sql');
  assert.equal(bundle,gps.split('\ncommit;')[0]+'\n'+budgetSql.replace('\nbegin;\n','\n'));
  await db.exec(bundle);await db.exec(bundle);
  assert.equal((await calendar(a)).budget.version,2);
  await db.exec(gps);
  const favoritesSql=await file('db/favorite-details.sql');
  const all=await file('db/diary-update.sql');
  assert.equal(all,bundle.split('\ncommit;')[0]+'\n'+favoritesSql.replace('\nbegin;\n','\n'));
  const star=async saved=>call('me/favorites','PUT',{storeId:store.id,saved});
  assert.equal((await star(true)).status,200);
  await db.exec(all);await db.exec(all);
  const favorites=async user=>(await call('me/favorites','GET',undefined,user)).json();
  const original=(await favorites(a)).details[store.id];
  assert.equal(original.plan,'saved');
  const info={storeId:store.id,revision:original.revision,plan:'again',tags:'Soup',note:'private',remove:false};
  const editFavorite=(changes={},user=a)=>call('me/favorite-details','PUT',{...info,...changes},user);
  assert.equal((await editFavorite({},null)).status,401);
  assert.equal((await editFavorite({},b)).status,409);
  assert.equal((await editFavorite({note:'x'.repeat(501)})).status,400);
  for(let i=0;i<2;i++)assert.equal((await editFavorite()).status,200);
  assert.deepEqual((await favorites(b)).details,{});
  assert.equal((await star(false)).status,409);
  assert.equal((await editFavorite({remove:true})).status,409);
  const edited=(await favorites(a)).details[store.id];
  assert.equal(edited.note,'private');
  assert.equal((await editFavorite({remove:true,revision:edited.revision})).status,200);
  assert.deepEqual((await favorites(a)).ids,[]);
  assert.equal((await star(true)).status,200);
  assert.equal((await editFavorite()).status,409);
  const unavailable=await availability();
  assert.equal(unavailable.gpsStatus,'no_location');
  assert.equal((await call(base+'/capture-token','POST',{})).status,409);
  await db.query('insert into store_locations values ($1,37,127)',[store.id]);
  const eligible=await availability();
  assert.equal(eligible.gpsStatus,'ready');
  assert.ok(!JSON.stringify(eligible).includes('latitude'));
  const issue=async()=> (await call(base+'/capture-token','POST',{})).json();
  const far=await issue(), inaccurate=await issue(), expired=await issue();
  await db.query("update captures set issued_at=issued_at-interval '6 minutes' where token=$1",[expired.token]);
  const ticket=await issue();
  assert.ok(ticket.token);
  const photo=crypto.randomUUID(),path='food-photos/'+photo;
  const image=png([0,1,2,3,255],true);
  assert.equal((await call(path,'PUT',image)).status,201);
  assert.equal((await call(path,'PUT',image)).status,200);
  assert.equal((await call(path,'PUT',png([0,1,3,4,255]))).status,409);
  const payload={visitId:visit.id,menuId:menu,stars:4,foodUploadId:photo,body:'good',visibility:'private'};
  const key={'idempotency-key':crypto.randomUUID()};
  const saved=await call('reviews','POST',payload,a,key);
  assert.equal(saved.status,201);
  const review=(await saved.json()).id;
  assert.equal((await (await call('reviews','POST',payload,a,key)).json()).id,review);
  assert.equal((await call(path,'GET',undefined,b)).status,404);
  const privateRead=await call(path);
  assert.equal(privateRead.status,200);
  assert.ok(!Buffer.from(await privateRead.arrayBuffer()).includes('private-location'));
  const gpsData={uploadId:photo,captureToken:ticket.token,latitude:37,longitude:127,accuracyM:5};
  const verifyKey={'idempotency-key':crypto.randomUUID()};
  const check=(data,user=a)=>call(base+'/verification','PUT',data,user,verifyKey);
  assert.equal((await check(gpsData,b)).status,404);
  assert.equal((await check({...gpsData,accuracyM:-1})).status,400);
  await db.exec("reset request.headers; set role authenticated");
  await one("select set_config('test.subject',$1,false)",[a]);
  await assert.rejects(one('select public.food_diary_pilot_verify($1,$2,$3,$4,37,127,5)',
    [visit.id,crypto.randomUUID(),ticket.token,photo]),{code:'PT403'});
  await db.exec('reset role');
  for(const attempt of [
    {captureToken:far.token,latitude:38},
    {captureToken:inaccurate.token,accuracyM:51},
    {captureToken:expired.token},
  ]){
    const denied=await call(base+'/verification','PUT',{...gpsData,...attempt});
    assert.equal(denied.status,200);
    assert.equal((await denied.json()).verification,'general');
  }
  assert.equal((await availability()).items.length,1);
  assert.equal(await one("select count(*)::int from record_mission_credits where mission='daily_verify'"),0);
  const result=await check(gpsData);
  assert.equal(result.status,200);
  assert.equal((await result.json()).verification,'verified');
  assert.equal((await (await check(gpsData)).json()).verification,'verified');
  assert.equal((await availability()).gpsStatus,'closed');
  assert.equal(await one("select count(*)::int from record_mission_credits where mission='daily_verify'"),1);
  const url='reviews/'+review;
  const pub=()=>call(url+'/photo','GET',undefined,null);
  assert.equal((await pub()).status,404);
  const edit={stars:5,body:'great',oldStars:4,oldBody:'good'};
  assert.equal((await call(url,'PATCH',{visibility:'public',body:'ignored'})).status,400);
  assert.equal((await call(url,'PATCH',edit,b)).status,404);
  assert.equal((await call(url,'PATCH',{...edit,stars:3.5})).status,400);
  assert.equal((await call(url,'PATCH',edit)).status,200);
  assert.equal((await call(url,'PATCH',{...edit,stars:1})).status,409);
  assert.equal((await call(url,'PATCH',{visibility:'public'})).status,200);
  assert.equal((await pub()).status,200);
  assert.equal((await call(url,'PATCH',{visibility:'private'})).status,200);
  assert.equal((await pub()).status,404);
  assert.equal((await call(url,'DELETE')).status,200);
  assert.equal(await one("select count(*)::int from pilot_objects"),0);
  const receipt=crypto.randomUUID();
  assert.equal((await call('receipts/'+receipt,'PUT',image)).status,201);
  const expense=(id,n)=>call('visits/'+visit.id,'PATCH',{receiptUploadId:id},a,{'if-match':'"'+n+'"'});
  assert.equal((await expense(receipt,0)).status,200);
  assert.equal((await call('receipts/'+receipt,'GET',undefined,b)).status,404);
  assert.equal((await expense(null,1)).status,200);
  assert.equal(await one("select count(*)::int from pilot_objects"),0);
  const board=crypto.randomUUID();
  assert.equal((await call('menu-boards/'+board,'PUT',image)).status,201);
  assert.equal((await call('menu-submissions','POST',{storeId:store.id,candidate:{name:'tea',priceKrw:500},menuBoardUploadIds:[board]})).status,202);
  assert.equal((await call('menu-boards/'+board)).status,200);
  await db.query(`insert into pilot_objects(path,owner_id,photo_id,kind,pixels,digest)
    select 'fixture-'||n,$1,gen_random_uuid(),'food',decode('00','hex'),'fixture' from generate_series(1,299) n`,[a]);
  assert.equal((await call('food-photos/'+crypto.randomUUID(),'PUT',image)).status,413);
  await db.query('insert into withdrawals(member_id) values($1)',[a]);
  assert.equal(await one("select count(*)::int from pilot_objects"),0);
});
