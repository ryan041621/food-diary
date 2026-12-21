import test from 'node:test';
import assert from 'node:assert/strict';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {readFile} from 'node:fs/promises';
import {schemaFiles, takeBackup, restoreInto, seal, unseal, managementQuery} from '../scripts/db_backup.mjs';

const sqlFile = name => readFile(new URL('../db/' + name + '.sql', import.meta.url), 'utf8');
const key = label => (label + '-' + crypto.randomUUID()).slice(0, 40);

// 운영과 같은 순서로 설치한 가상 원본. 운영 주소·키·회원 데이터는 쓰지 않습니다.
async function source() {
  const db = new PGlite({extensions: {pgcrypto}});
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject',true),'')::uuid$$;`);
  for (const name of schemaFiles) await db.exec(await sqlFile(name));
  await db.exec(`set search_path to "$user", public; set timezone to 'UTC'`);
  return db;
}
const rows = db => async sql => (await db.query(sql)).rows;
const one = async (db, sql, args = []) => Object.values((await db.query(sql, args)).rows[0])[0];

async function seed(db) {
  const member = name => one(db, 'insert into food_diary.members(nickname,profile_completed) values($1,true) returning id', [name]);
  const writer = await member('writer'), reporter = await member('reporter');
  const store = await one(db, "insert into food_diary.stores(name,address,origin) values('Cafe','Street','admin_observed') returning id");
  const menu = await one(db, "insert into food_diary.menus(store_id,name) values($1,'Tea') returning id", [store]);
  const visit = await one(db, `insert into food_diary.visits(member_id,store_id,recorded_date,activity_date,paid_krw,private_note)
    values($1,$2,current_date,current_date,12000,'메모 "따옴표"와 줄바꿈\n') returning id`, [writer, store]);
  const asset = await one(db, "insert into food_diary.food_assets(member_id,storage_key,sha256) values($1,'food/x/y.png',repeat('a',64)) returning id", [writer]);
  const review = await one(db, `insert into food_diary.reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,body,visibility,tags)
    values($1,$2,$3,$4,$5,5,'맛있음','public',array['맛있어요','친절해요']) returning id`, [writer, store, visit, menu, asset]);
  for (let i = 0; i < 3; i++)
    await db.query("insert into food_diary.reports(reporter,entity_type,entity_id,reason,request_key) values($1,'review',$2,'check',$3)", [reporter, review, key('r' + i)]);
  await db.query("delete from food_diary.reports where queue_no = (select max(queue_no) from food_diary.reports)");
  await db.query(`insert into food_diary.pilot_objects(path,owner_id,photo_id,kind,pixels,digest)
    values('food/'||$1||'/p.png',$1::uuid,gen_random_uuid(),'food',decode('89504e470d0a1a0a00ff','hex'),'d')`, [writer]);
  await db.query("insert into food_diary.regions(name,depth) values('서울',1)");
  return {writer, visit};
}

test('QA-104 logical backup restores into an isolated database with identical table digests', async t => {
  const db = await source();
  t.after(() => db.close());
  const {writer, visit} = await seed(db);
  const backup = await takeBackup(rows(db));
  assert.equal(backup.timezone, 'UTC');
  assert.equal(backup.digests.reports.rows, 2);
  assert.equal(backup.digests.members.rows, 2);
  assert.ok(Object.keys(backup.sequences).length >= 1, 'identity sequences recorded');

  // 암호화 왕복: 잘못된 암호는 거절, 같은 암호는 원본 그대로.
  const sealed = seal(backup, 'correct horse');
  assert.equal(sealed.encrypted, true);
  assert.doesNotMatch(sealed.text, /writer|Cafe|메모/);
  assert.throws(() => unseal(sealed.text, 'wrong'));
  assert.throws(() => unseal(sealed.text), /BACKUP_PASSPHRASE/);
  const restoredBackup = unseal(sealed.text, 'correct horse');
  assert.deepEqual(restoredBackup, backup);

  const target = new PGlite({extensions: {pgcrypto}});
  t.after(() => target.close());
  const result = await restoreInto(target, restoredBackup);
  assert.equal(result.ok, true, JSON.stringify(result));
  assert.deepEqual(result.mismatched, []);
  assert.equal(result.rows.members, 2);
  assert.equal(result.rows.pilot_objects, 1);

  // 복원본에서 식별 번호는 이어서 발급되고(재사용 없음), 생성 열과 바이트 열이 보존됩니다.
  const nextQueue = await one(target, "insert into food_diary.reports(reporter,entity_type,entity_id,reason,request_key) select reporter,entity_type,entity_id,'again',$1 from food_diary.reports limit 1 returning queue_no", [key('n')]);
  assert.equal(Number(nextQueue), 4);
  assert.equal(await one(target, "select parent_depth from food_diary.regions where name='서울'"), 0);
  assert.equal(await one(target, "select encode(pixels,'hex') from food_diary.pilot_objects"), '89504e470d0a1a0a00ff');
  assert.equal(await one(target, 'select paid_krw from food_diary.visits where id=$1', [visit]), 12000);

  // 앱 경로(RPC)도 복원본에서 동작: 본인은 자기 방문을 보고 비회원은 거절됩니다.
  await target.exec('set role authenticated');
  try {
    await target.query("select set_config('request.jwt.claim.sub',$1,false)", [writer]);
    const recent = await one(target, 'select public.food_diary_recent_visits()');
    assert.match(JSON.stringify(recent), new RegExp(visit));
  } finally { await target.exec('reset role'); }
  await target.exec('set role anon');
  try { await assert.rejects(target.query('select * from food_diary.visits'), {code: '42501'}); }
  finally { await target.exec('reset role'); }
});

test('QA-104 restore stops on schema drift and detects altered rows', async t => {
  const db = await source();
  t.after(() => db.close());
  await seed(db);
  const backup = await takeBackup(rows(db));

  const drift = structuredClone(backup);
  drift.fingerprint.columns.push('members.extra text');
  const a = new PGlite({extensions: {pgcrypto}});
  t.after(() => a.close());
  const stopped = await restoreInto(a, drift);
  assert.equal(stopped.ok, false);
  assert.equal(stopped.stage, 'schema');
  assert.equal(await one(a, 'select count(*) from food_diary.members'), 0, 'no data loaded after schema mismatch');

  const tampered = structuredClone(backup);
  tampered.tables.visits[0].paid_krw = 1;
  const b = new PGlite({extensions: {pgcrypto}});
  t.after(() => b.close());
  const caught = await restoreInto(b, tampered);
  assert.equal(caught.ok, false);
  assert.deepEqual(caught.mismatched, ['visits']);

  await assert.rejects(takeBackup(async sql => {
    const out = await rows(db)(sql);
    if (out[0].snapshot) out[0].snapshot.tables.members.pop();
    return out;
  }), /Incomplete table/);
});

test('QA-104 management API client only sends read-only queries', async () => {
  const sent = [];
  const query = managementQuery({ref: 'abcdefghijklmnopqrst', token: 't', fetchImpl: async (url, init) => {
    sent.push({url, body: JSON.parse(init.body)});
    return new Response('[{"x":1}]', {status: 200});
  }});
  assert.deepEqual(await query('select 1'), [{x: 1}]);
  assert.equal(sent[0].url, 'https://api.supabase.com/v1/projects/abcdefghijklmnopqrst/database/query');
  assert.equal(sent[0].body.read_only, true);
  assert.throws(() => managementQuery({ref: 'bad', token: 't'}));
  const failing = managementQuery({ref: 'abcdefghijklmnopqrst', token: 't', fetchImpl: async () => new Response('secret detail', {status: 400})});
  await assert.rejects(failing('select 1'), error => error.message === 'Management API query failed: HTTP 400');
});
