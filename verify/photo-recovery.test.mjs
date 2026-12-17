import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash, randomUUID as id} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {Miniflare} from 'miniflare';
import {migrationBundle} from '../scripts/pending_sql.mjs';
import {recoverPhotoSet} from '../scripts/recover_photo.mjs';

const sha = data => createHash('sha256').update(data).digest('hex');
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=','base64');
const put = (bucket,key,bytes=png) => bucket.put(key,bytes,{customMetadata:{sha256:sha(bytes)}});
const manifest = async db => new Map((await db.query(
  "select encode(fingerprint,'hex') fp,content_hash from food_diary.recovery_manifest"
)).rows.map(row=>[row.fp,row.content_hash]));
const one = async (db,sql,args=[]) => Object.values((await db.query(sql,args)).rows[0])[0];

test('QA-104 recover a newer database with an older, incomplete photo archive',async t=>{
  const mf = new Miniflare({modules:true,script:'export default {fetch(){return new Response(null)}}',
    compatibilityDate:'2026-07-30',r2Buckets:['ARCHIVE','RESTORE']});
  t.after(()=>mf.dispose());
  const backup = await mf.getR2Bucket('ARCHIVE');
  const dest = await mf.getR2Bucket('RESTORE');
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(async()=>{if(!db.closed) await db.close();});
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for(const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar'])
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  const bundle = await migrationBundle();
  await db.exec(bundle.sql);
  const sql = (query,args) => one(db,query,args);
  const owner=id(), departed=id(), peer=id();
  await db.query("insert into members(id,nickname,profile_completed) values($1,'Owner',true),($2,'Gone',true),($3,'Peer',true)",[owner,departed,peer]);
  const store = await sql("insert into stores(name,address,origin) values('Cafe','Street','admin_observed') returning id");
  const menu = await sql("insert into menus(store_id,name) values($1,'Tea') returning id",[store]);
  const meal = async (actor,bytes=png)=>{
    const visit = await sql('insert into visits(member_id,store_id,recorded_date,activity_date,paid_krw) values($1,$2,current_date,current_date,12000) returning id',[actor,store]);
    const photo=id(), key='food/'+actor+'/'+photo+'.png';
    await db.query('insert into food_assets(id,member_id,storage_key,sha256) values($1,$2,$3,$4)',[photo,actor,key,sha(bytes)]);
    await db.query("insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,visibility) values($1,$2,$3,$4,$5,5,'private')",[actor,store,visit,menu,photo]);
    return {photo,key,visit,bytes};
  };

  // T1: the archive still contains two references that will later become invalid.
  const keep=await meal(owner), removed=await meal(owner,Buffer.from('deleted fixture')),
    gone=await meal(departed,Buffer.from('withdrawn fixture'));
  for(const item of [keep,removed,gone]) await put(backup,item.key,item.bytes);
  const board=id(), boardKey='menu/'+owner+'/'+board+'.png';
  const candidate=await sql("insert into menu_candidates(store_id,contributor_id,name) values($1,$2,'Soup') returning id",[store,owner]);
  await db.query('insert into menu_boards values($1,$2,1,$3)',[board,candidate,sha(png)]);
  // Even internally consistent backup metadata must match the trusted DB hash.
  await put(backup,boardKey,Buffer.from('damaged'));

  // T2: a new receipt exists, a review was deleted and a real withdrawal RPC ran.
  const receipt=id(), receiptKey='receipt/'+owner+'/'+receipt+'.png';
  await db.query('insert into receipts(id,member_id,visit_id) values($1,$2,$3)',[receipt,owner,keep.visit]);
  await db.query('update reviews set deleted_at=now() where food_asset_id=$1',[removed.photo]);
  await db.exec('set role authenticated');
  await sql("select set_config('test.subject',$1,false)",[departed]);
  const session=sid=>sql("select set_config('request.jwt.claims',$1,false)",[JSON.stringify({
    session_id:sid,amr:[{method:'password',timestamp:Math.floor(Date.now()/1000)}]
  })]);
  await session('old');
  const {challenge}=await sql('select public.food_diary_begin_withdrawal()');
  await session('fresh');
  assert.deepEqual(await sql('select public.food_diary_withdraw($1)',[challenge]),{status:'processing'});
  await db.exec('reset role');
  const current=await manifest(db);
  assert.deepEqual(current,new Map([[sha(keep.key),sha(png)],[sha(boardKey),sha(png)],[sha(receiptKey),null]]));
  const snapshot=await db.dumpDataDir('none');
  await db.close();

  const start=performance.now();
  const copy=new PGlite({extensions:{pgcrypto},loadDataDir:snapshot});
  t.after(()=>copy.close());
  const read=(query,args)=>one(copy,query,args);
  assert.equal(await read('select public.food_diary_bundle_id()'),bundle.digest);
  assert.equal(await read('select count(*) from food_diary.withdrawals where member_id=$1',[departed]),1);
  assert.deepEqual(await manifest(copy),current);
  const databaseMs=performance.now()-start;

  const preflight=performance.now();
  const first=await recoverPhotoSet(backup,dest,current);
  const preflightMs=performance.now()-preflight;
  assert.deepEqual(first,{verified:false,expected:3,excluded:2,missing:1,corrupt:1,
    unexpected:0,conflicts:0,restored:0,alreadyPresent:0});
  assert.equal((await dest.list()).objects.length,0);
  // Supply known-good replacements only to the synthetic archive.
  await put(backup,boardKey);
  await put(backup,receiptKey);
  const retry=performance.now();
  const fixed=await recoverPhotoSet(backup,dest,current);
  const retryMs=performance.now()-retry;
  assert.deepEqual(fixed,{...first,verified:true,missing:0,corrupt:0,restored:3});
  const repeated=await recoverPhotoSet(backup,dest,current);
  assert.deepEqual(repeated,{...fixed,restored:0,alreadyPresent:3});
  for(const key of [gone.key,removed.key]){
    assert.ok(await backup.head(key));
    assert.equal(await dest.head(key),null);
  }
  for(const key of [keep.key,boardKey,receiptKey]){
    assert.equal(sha(Buffer.from(await (await dest.get(key)).arrayBuffer())),sha(png));
  }
  await copy.exec('set role authenticated');
  const login=user=>read("select set_config('test.subject',$1,false)",[user]);
  const receiptOwner=()=>read('select public.food_diary_receipt_owner($1)',[receipt]);
  const visit=()=>read('select public.food_diary_visit($1)',[keep.visit]);
  await login(owner);
  assert.equal((await visit()).paidKrw,12000);
  assert.equal(await receiptOwner(),owner);
  assert.equal(await read('select public.food_diary_photo_owner($1)',[removed.photo]),null);
  await login(peer);
  assert.equal(await visit(),null);
  assert.equal(await receiptOwner(),null);
  await login(departed);
  await assert.rejects(read('select public.food_diary_profile()'),{code:'PT401'});
  t.diagnostic(JSON.stringify({databaseMs:Math.round(databaseMs),preflightMs:Math.round(preflightMs),
    retryMs:Math.round(retryMs),first,fixed,repeated}));
});

// Small paginated buckets let us interrupt I/O at precise points without a network.
function fixture() {
  const files=new Map();
  return {
    files,
    async list({cursor}) {
      const keys=[...files.keys()].sort();
      const start=Number(cursor??0);
      return {objects:keys.slice(start,start+1).map(key=>({key})),
        truncated:keys.length>start+1,cursor:String(start+1)};
    },
    async get(key) {
      const bytes=files.get(key);
      if(!bytes) return null;
      return {arrayBuffer:async()=>bytes,customMetadata:{sha256:sha(bytes)}};
    },
    async put(key,data,options) {
      assert.equal(options.onlyIf.etagDoesNotMatch,'*');
      if(files.has(key)) return null;
      files.set(key,Buffer.from(data));
      return {};
    },
  };
}

test('QA-104 a partial write can resume without overwriting an earlier page',async()=>{
  const source=fixture(), target=fixture();
  const keys=['food','receipt','store'].map(kind=>kind+'/'+id()+'/'+id()+'.png');
  for(const key of keys) source.files.set(key,png);
  const current=new Map(keys.map(key=>[sha(key),key.startsWith('receipt/')?null:sha(png)]));
  const write=target.put;
  let attempts=0;
  target.put=async (...args)=>{
    if(++attempts===2) throw Error('private '+args[0]);
    return write(...args);
  };
  await assert.rejects(recoverPhotoSet(source,target,current),
    {message:'Recovery incomplete. Recheck isolated storage before retry.'});
  assert.equal(target.files.size,1);
  const retry=await recoverPhotoSet(source,target,current);
  assert.equal(retry.verified,true);
  assert.equal(retry.restored,2);
  assert.equal(retry.alreadyPresent,1);
  assert.equal(attempts,4);
});

test('QA-104 reject conflicting or stale destination files and incomplete listings',async()=>{
  const source=fixture(), target=fixture();
  const key='food/'+id()+'/'+id()+'.png';
  const stale='receipt/'+id()+'/'+id()+'.png';
  const current=new Map([[sha(key),sha(png)]]);
  source.files.set(key,png);
  target.files.set(key,Buffer.from('conflict'));
  target.files.set(stale,png);
  const result=await recoverPhotoSet(source,target,current);
  assert.equal(result.verified,false);
  assert.equal(result.conflicts,1);
  assert.equal(result.unexpected,1);
  assert.equal(result.restored,0);
  assert.equal(target.files.get(key).toString(),'conflict');
  assert.equal(target.files.has(stale),true);
  await assert.rejects(recoverPhotoSet(source,source,current),/Separate/);
  await assert.rejects(recoverPhotoSet(source,target,null),/manifest/);
  await assert.rejects(recoverPhotoSet(source,target,new Map([[sha(key),'broken']])),/manifest/);
  for(const cursor of [undefined,'stuck']){
    const broken={list:async()=>({objects:[],truncated:true,cursor})};
    await assert.rejects(recoverPhotoSet(broken,target,current),/incomplete/);
  }
});

test('QA-104 a changed receipt or a late destination mismatch must block verification',async()=>{
  const key='receipt/'+id()+'/'+id()+'.png';
  const current=new Map([[sha(key),null]]);
  const source=fixture(), target=fixture();
  source.files.set(key,png);
  const read=source.get;
  let reads=0;
  source.get=async name=>{
    if(++reads===2) source.files.set(name,Buffer.from('changed receipt'));
    return read(name);
  };
  await assert.rejects(recoverPhotoSet(source,target,current),/incomplete/);
  assert.equal(target.files.size,0);
  source.files.set(key,png);
  const list=target.list;
  target.list=async options=>{
    if(target.files.has(key)) target.files.set(key,Buffer.from('changed after copy'));
    return list(options);
  };
  const result=await recoverPhotoSet(source,target,current);
  assert.equal(result.verified,false);
  assert.equal(result.conflicts,1);
});
