import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {Miniflare} from 'miniflare';
import {pendingSql} from '../scripts/pending_sql.mjs';
import {cleanPhotos} from '../worker/photo-cleanup.mjs';

const sqlFile = path => readFile(new URL('../'+path, import.meta.url), 'utf8');
const id = () => crypto.randomUUID();
const pathFor = (kind, actor, photo) => `${kind}/${actor}/${photo}.png`;

test('QA-108 closing a trial account separates denial, Auth and media evidence', async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar'])
    await db.exec(await sqlFile('db/'+name+'.sql'));
  await db.exec(await pendingSql());
  for (const name of ['phase2','photo-pilot','diary-update','review-tags'])
    await db.exec(await sqlFile('db/'+name+'.sql'));

  const one = async (sql, args=[]) => Object.values((await db.query(sql,args)).rows[0])[0];
  const report = await sqlFile('scripts/check_withdrawals.sql');
  const status = async () => (await db.query(report)).rows;
  const expectStage = async stage => assert.deepEqual(await status(), [{stage,accounts:1}]);
  assert.deepEqual(await status(), []);
  const owner = id(), peer = id(), food = id(), receipt = id(), board = id(), sign = id();
  await db.query("insert into members(id,nickname,profile_completed) values($1,'Trial',true),($2,'Peer',true)",[owner,peer]);
  const store = await one("insert into stores(name,address,origin) values('Cafe','Street','admin_observed') returning id");
  const visit = await one('insert into visits(member_id,store_id,recorded_date,activity_date) values($1,$2,current_date,current_date) returning id',[owner,store]);
  const candidate = await one("insert into menu_candidates(store_id,contributor_id,name) values($1,$2,'Tea') returning id",[store,owner]);
  const photos = [['food',food],['receipt',receipt],['menu',board],['store',sign]];
  const paths = photos.map(([kind,photo]) => pathFor(kind,owner,photo));
  await db.query("insert into food_assets(id,member_id,storage_key,sha256) values($1,$2,$3,repeat('a',64))",[food,owner,paths[0]]);
  await db.query("insert into receipts(id,member_id,visit_id) values($1,$2,$3)",[receipt,owner,visit]);
  await db.query("insert into menu_boards values($1,$2,1,repeat('b',64))",[board,candidate]);
  await db.query(`insert into store_submissions(author,name,address,lat,lng,photo,digest,request_key)
    values($1,'Cafe','Street',37,127,$2,repeat('c',64),'trial-request-123')`,[owner,sign]);
  const peerPhoto = id(), peerKey = pathFor('food',peer,peerPhoto);
  await db.query("insert into food_assets(id,member_id,storage_key,sha256) values($1,$2,$3,repeat('d',64))",[peerPhoto,peer,peerKey]);
  const menu = await one("insert into menus(store_id,name) values($1,'Coffee') returning id",[store]);
  const peerVisit = await one('insert into visits(member_id,store_id,recorded_date,activity_date) values($1,$2,current_date,current_date) returning id',[peer,store]);
  await db.query(`insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,visibility)
    values($1,$2,$3,$4,$5,5,'public'),($6,$2,$7,$4,$8,4,'private')`,
    [owner,store,visit,menu,food,peer,peerVisit,peerPhoto]);
  const pilot = (actor,kind,photo) => db.query(`insert into pilot_objects(path,owner_id,photo_id,kind,pixels,digest)
    values($1,$2,$3,$4,decode('00','hex'),'fixture')`,[pathFor(kind,actor,photo),actor,photo,kind]);
  for (const [kind,photo] of photos.slice(0,3)) await pilot(owner,kind,photo);
  await pilot(owner,'food',id()); // Unattached upload.
  await pilot(peer,'food',peerPhoto);

  // Mirror the references in a local R2 bucket to exercise the optional cleanup path.
  const mf = new Miniflare({script:'export default {fetch(){return new Response(null)}}',
    modules:true,compatibilityDate:'2026-07-30',r2Buckets:['PHOTOS']});
  t.after(() => mf.dispose());
  const bucket = await mf.getR2Bucket('PHOTOS');
  const fresh = pathFor('receipt',owner,id());
  for (const key of [...paths,peerKey,fresh]) await bucket.put(key,'fixture');
  const signingKey = 'a'.repeat(64);
  await db.query('insert into photo_signing(secret) values($1)',[signingKey]);
  const now = Date.now();
  let aged = false, interrupt = true;
  const storage = {
    get:key => bucket.get(key),
    async list(options) {
      const page = await bucket.list(options);
      assert.equal(page.truncated,false);
      // Only vary object age. The signed RPC must use the database clock.
      return {...page,objects:page.objects.map(({key}) => ({
        key,uploaded:new Date(now - (key===fresh && !aged ? 1 : 9)*86400000)
      }))};
    },
    async delete(keys) {
      if (interrupt) {
        interrupt = false;
        await bucket.delete(keys[0]);
        throw Error('Simulated interruption');
      }
      await bucket.delete(keys);
    }
  };
  const run = mode => cleanPhotos({SUPABASE_URL:'https://test.supabase.co',
    SUPABASE_PUBLISHABLE_KEY:'sb_publishable_fixture',PHOTO_SIGNING_KEY:signingKey,
    PHOTO_CLEANUP_MODE:mode,PHOTO_CLEANUP_DAYS:'7',FOOD_PHOTOS:storage},now,async (_,request) => {
    const {batch_input,proof_input} = JSON.parse(request.body);
    await db.exec('set role anon');
    try {
      return Response.json(await one('select public.food_diary_cleanup_batch($1,$2)',[batch_input,proof_input]));
    } finally { await db.exec('reset role'); }
  });
  assert.equal((await run('preview')).eligible,0);
  assert.equal(await one('select count(*) from recovery_manifest'),5);
  const session = async sid => {
    await one("select set_config('test.subject',$1,false)",[owner]);
    await one("select set_config('request.jwt.claims',$1,false)",[JSON.stringify({
      session_id:sid,amr:[{method:'password',timestamp:Math.floor(Date.now()/1000)}]
    })]);
  };
  await db.exec('set role anon');
  await assert.rejects(status(),{code:'42501'});
  await db.exec('set role authenticated');
  await assert.rejects(status(),{code:'42501'});
  await session('old');
  const {challenge} = await one('select public.food_diary_begin_withdrawal()');
  await session('fresh');
  const confirm = () => one('select public.food_diary_withdraw($1)',[challenge]);
  assert.deepEqual(await confirm(),{status:'processing'});
  await session('old');
  await assert.rejects(one('select public.food_diary_upload_actor()'),{code:'PT401'});
  await db.exec('reset role');
  await expectStage('both_pending');
  assert.deepEqual((await db.query('select path from pilot_objects')).rows,[{path:peerKey}]);
  assert.equal(await one('select count(*) from recovery_manifest'),1);
  assert.equal(await one("select fingerprint=sha256(convert_to($1,'UTF8')) from recovery_manifest",[peerKey]),true);

  await t.test('media evidence alone leaves Auth pending, invalid dates require review',async () => {
    await db.exec('begin');
    try {
      await db.query('update withdrawals set media_removed_at=now() where member_id=$1',[owner]);
      await expectStage('auth_pending');
      await db.query("update withdrawals set auth_removed_at=requested_at-interval '1 minute' where member_id=$1",[owner]);
      await expectStage('recheck');
    } finally { await db.exec('rollback'); }
  });

  await t.test('partial deletion retries only remaining objects and preserves the peer', async () => {
    // Simulated operator confirmation, no external account is accessed.
    await db.query('update withdrawals set auth_removed_at=now() where member_id=$1',[owner]);
    await expectStage('media_pending');
    assert.equal((await run('preview')).eligible,4);
    assert.equal(await one('select count(*) from retired_objects'),0);
    await assert.rejects(run('erase'),/Simulated interruption/);
    assert.equal(await one('select count(*) from retired_objects'),4);
    await expectStage('media_pending');
    assert.equal((await run('erase')).eligible,3);
    assert.equal((await run('erase')).eligible,0);
    const keys = async () => (await bucket.list()).objects.map(o=>o.key).sort();
    assert.deepEqual(await keys(),[fresh,peerKey].sort());
    await expectStage('media_pending');
    aged = true;
    assert.equal((await run('erase')).eligible,1);
    assert.equal((await run('erase')).eligible,0);
    assert.deepEqual(await keys(),[peerKey]);
    assert.equal(await (await bucket.get(peerKey)).text(),'fixture');
    assert.equal(await one('select count(*) from retired_objects'),5);
    await expectStage('media_pending');
    await db.query('update withdrawals set media_removed_at=now() where member_id=$1',[owner]);
    await expectStage('both_recorded');
    await db.exec('set role authenticated');
    assert.deepEqual(await confirm(),{status:'processing'});
    await assert.rejects(one('select public.food_diary_profile()'),{code:'PT401'});
    await db.exec('reset role');
    await expectStage('both_recorded');
    await pilot(owner,'menu',id()); // Simulate an inconsistent restore.
    await expectStage('recheck');
  });
});
