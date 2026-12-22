import {recoverPhoto} from '../scripts/recover_photo.mjs';
import {Miniflare} from 'miniflare';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createHash,createHmac} from 'node:crypto';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import {cleanPhotos} from '../worker/photo-cleanup.mjs';

const id=()=>crypto.randomUUID();
const secret='b'.repeat(64);
const day=86400000;
const settings={SUPABASE_URL:'https://test.supabase.co',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test',
  PHOTO_SIGNING_KEY:secret,PHOTO_CLEANUP_DAYS:'7',PHOTO_CLEANUP_MODE:'erase'};

test('cleanup defaults off and never advances on untrusted results or a storage outage',async()=>{
  assert.deepEqual(await cleanPhotos({}),{enabled:false});
  const now=Date.now();
  const key='food/'+id()+'/'+id()+'.png';
  let cursor,attempts=0;
  const bucket={
    get:async()=>cursor?{text:async()=>cursor}:null,
    list:async opts=>({objects:opts.cursor?[]:[{key,uploaded:new Date(now-8*day)}],truncated:!opts.cursor,cursor:'next'}),
    put:async(_,value)=>{cursor=value;},
    delete:async keys=>{
      if(typeof keys==='string'){cursor=null;return;}
      assert.deepEqual(keys,[key]);
      if(!attempts++) throw Error('offline');
    },
  };
  const env={...settings,FOOD_PHOTOS:bucket};
  await assert.rejects(cleanPhotos({...env,PHOTO_CLEANUP_DAYS:''},now),/configuration/);
  await assert.rejects(cleanPhotos(env,now,async()=>Response.json(['other'])),/Invalid cleanup batch/);
  await assert.rejects(cleanPhotos(env,now,async()=>new Response(null,{status:503})),/authorization/);
  await assert.rejects(cleanPhotos(env,now,async(_,init)=>{
    assert.equal(init.redirect,'manual');
    return Response.redirect('https://redirect.invalid/blocked',307);
  }),/authorization/);
  assert.equal(attempts,0);
  assert.equal(cursor,undefined);
  const run=()=>cleanPhotos(env,now,async()=>Response.json([key]));
  await assert.rejects(run(),/offline/);
  assert.equal(cursor,undefined);
  assert.equal((await run()).eligible,1);
  assert.equal(cursor,'next');
  assert.equal((await run()).more,false);
  assert.equal(cursor,null);
});

test('signed cleanup protects attachments and reservations survive a fresh database restore',async t=>{
  let db=new PGlite({extensions:{pgcrypto}});
  t.after(async()=>{if(!db.closed) await db.close();});
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for(const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar'])
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  await db.exec(await pendingSql());
  const one=async(sql,args=[])=>Object.values((await db.query(sql,args)).rows[0])[0];
  const actor=await one("insert into members(nickname,profile_completed) values('tester',true) returning id");
  const store=await one("insert into stores(name,address,origin) values('Cafe','Street','admin_observed') returning id");
  const menu=await one("insert into menus(store_id,name) values($1,'Rice') returning id",[store]);
  const visit=await one("insert into visits(member_id,store_id,recorded_date,activity_date,paid_krw) values($1,$2,current_date,current_date,7300) returning id",[actor,store]);
  await db.query('insert into photo_signing(secret) values($1)',[secret]);
  const key=(kind,photo=id())=>kind+'/'+actor+'/'+photo+'.png';
  const food=async(deleted,letter)=>{
    const photo=id();
    await db.query('insert into food_assets(id,member_id,storage_key,sha256) values($1,$2,$3,$4)',[photo,actor,key('food',photo),letter.repeat(64)]);
    await db.query("insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,visibility,deleted_at) values($1,$2,$3,$4,$5,5,'private',$6)",[actor,store,visit,menu,photo,deleted]);
    return key('food',photo);
  };
  const live=await food(null,'a'),recent=await food(new Date(),'b'),deleted=await food(new Date(Date.now()-9*day),'c');
  const receipt=id(),retired=id(),board=id(),sign=id();
  await db.query('insert into receipts(member_id,id,visit_id,retired_at) values($1,$2,$3,null),($1,$4,$3,now())',[actor,receipt,visit,retired]);
  const candidate=await one("insert into menu_candidates(store_id,contributor_id,name) values($1,$2,'Tea') returning id",[store,actor]);
  await db.query("insert into menu_boards values($1,$2,1,repeat('d',64))",[board,candidate]);
  await db.query("insert into store_submissions(author,name,address,lat,lng,photo,digest,request_key) values($1,'X','Road',37,127,$2,repeat('e',64),'operator-test-123')",[actor,sign]);
  const orphan=id();
  const protectedKeys=[live,recent,key('receipt',receipt),key('store',sign),key('menu',board)];
  const remove=[deleted,key('receipt',retired),key('food',orphan),key('menu'),key('store'),key('receipt')];
  const now=Date.now(),fresh=key('food');
  const files=new Map([...protectedKeys,...remove,'other.bin',fresh].map(k=>[k,new Date(now-(k===fresh?1:9)*day)]));
  const bucket={get:async()=>null,list:async()=>({objects:Array.from(files,([key,uploaded])=>({key,uploaded})),truncated:false}),
    delete:async keys=>keys.forEach(k=>files.delete(k))};
  const rpc=(batch,proof)=>one('select public.food_diary_cleanup_batch($1,$2)',[batch,proof]);
  const send=async(_,request)=>{
    const {batch_input,proof_input}=JSON.parse(request.body);
    return Response.json(await rpc(batch_input,proof_input));
  };
  await db.exec('set role anon');
  await assert.rejects(rpc('{}','invalid'),{code:'PT403'});
  const stale=JSON.stringify({at:1,mode:'erase',days:7,keys:[live]});
  await assert.rejects(rpc(stale,createHmac('sha256',secret).update('cleanup:v1:'+stale).digest('hex')),{code:'PT400'});
  await assert.rejects(db.query('select * from food_diary.retired_objects'),{code:'42501'});
  const run=mode=>cleanPhotos({...settings,PHOTO_CLEANUP_MODE:mode,FOOD_PHOTOS:bucket},now,send);
  assert.equal((await run('preview')).eligible,remove.length);
  assert.ok(remove.every(k=>files.has(k)));
  await db.exec('reset role');
  assert.equal(await one('select count(*)::int from retired_objects'),0);
  await db.exec('set role anon');
  assert.equal((await run('erase')).eligible,remove.length);
  assert.deepEqual([...files.keys()],[...protectedKeys,'other.bin',fresh]);
  assert.equal((await run('erase')).eligible,0);
  await db.exec('reset role');
  const manifest=async()=> (await db.query("select encode(fingerprint,'hex') hash from food_diary.recovery_manifest")).rows.map(x=>x.hash).sort();
  const expected=protectedKeys.filter(k=>k!==recent).map(k=>createHash('sha256').update(k).digest('hex')).sort();
  assert.deepEqual(await manifest(),expected);
  const snapshot=await db.dumpDataDir('none');
  await db.close();
  db=new PGlite({extensions:{pgcrypto},loadDataDir:snapshot});
  await db.exec('set search_path=food_diary,pg_catalog');
  assert.deepEqual(await manifest(),expected);
  assert.equal(await one('select count(*)::int from retired_objects'),remove.length);
  await assert.rejects(db.query("insert into food_assets(id,member_id,storage_key,sha256) values($1,$2,$3,repeat('f',64))",[orphan,actor,key('food',orphan)]),{code:'PT409'});
  await db.exec('set role authenticated');
  await assert.rejects(db.query('select * from food_diary.recovery_manifest'),{code:'42501'});
  const subject=user=>one("select set_config('test.subject',$1,false)",[user]);
  await subject(actor);
  const get=()=>one('select public.food_diary_visit($1)',[visit]);
  assert.equal((await get()).paidKrw,7300);
  assert.equal((await get()).receiptUploadId,receipt);
  await subject(id());
  assert.equal(await get(),null);
  assert.equal(await one('select public.food_diary_receipt_owner($1)',[receipt]),null);
});

test('local R2 erasure and selective recovery preserve the content hash and exclude removed photos',async t=>{
  const worker=new Miniflare({script:'export default {fetch(){return new Response(null)}}',
    modules:true,compatibilityDate:'2026-07-30',r2Buckets:['SOURCE','RESTORED']});
  t.after(()=>worker.dispose());
  const source=await worker.getR2Bucket('SOURCE');
  const restored=await worker.getR2Bucket('RESTORED');
  const actor=id();
  const keep='receipt/'+actor+'/'+id()+'.png',remove='food/'+actor+'/'+id()+'.png';
  const body=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=','base64');
  const sha=async bytes=>Buffer.from(await crypto.subtle.digest('SHA-256',bytes)).toString('hex');
  const hash=await sha(body);
  const backup=new Map();
  for(const key of [keep,remove]){
    await source.put(key,body,{customMetadata:{sha256:hash},httpMetadata:{contentType:'image/png'}});
    const obj=await source.get(key);
    backup.set(key,{bytes:await obj.arrayBuffer(),metadata:obj.customMetadata});
  }
  const result=await cleanPhotos({...settings,FOOD_PHOTOS:source},Date.now()+9*day,async(_,request)=>{
    const {keys}=JSON.parse(JSON.parse(request.body).batch_input);
    assert.deepEqual(keys.sort(),[keep,remove].sort());
    return Response.json([remove]);
  });
  assert.equal(result.eligible,1);
  assert.equal(await source.head(remove),null);
  assert.ok(await source.head(keep));
  const manifest=new Map([[await sha(Buffer.from(keep)),null]]);
  const archive={get:async key=>({arrayBuffer:async()=>backup.get(key).bytes,customMetadata:backup.get(key).metadata})};
  for(const key of backup.keys()){
    assert.equal(await recoverPhoto(key,archive,restored,manifest),key===keep?'restored':'excluded');
  }
  assert.equal(await recoverPhoto(keep,archive,restored,manifest),'already-present');
  const invalid=new Map([[await sha(Buffer.from(keep)),'a'.repeat(64)]]);
  await assert.rejects(recoverPhoto(keep,archive,restored,invalid),/checksum/);
  await assert.rejects(recoverPhoto(keep,source,source,manifest),/Separate/);
  const recovered=await restored.get(keep);
  assert.equal(await sha(await recovered.arrayBuffer()),hash);
  assert.equal(recovered.customMetadata.sha256,hash);
  assert.equal(await restored.head(remove),null);
});
