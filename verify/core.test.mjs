import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import {test} from 'node:test';

const sql = await readFile(new URL('../db/core.sql', import.meta.url), 'utf8');
const api = JSON.parse(await readFile(new URL('../api/openapi.json', import.meta.url), 'utf8'));
const enginePath = process.env.FOOD_DIARY_PGLITE;
const {PGlite} = await import(enginePath ? pathToFileURL(enginePath).href : '@electric-sql/pglite');

test('OpenAPI references, route parameters and review constraints', () => {
  function walk(value) {
    if (value === null || typeof value !== 'object') return;
    if (value.$ref) {
      assert.match(value.$ref, /^#\//);
      assert.ok(value.$ref.slice(2).split('/').reduce((node, part) => node?.[part], api), value.$ref);
    }
    for (const child of Object.values(value)) walk(child);
  }
  walk(api);
  const operationIds = new Set();
  for (const [path, methods] of Object.entries(api.paths)) {
    for (const [method, operation] of Object.entries(methods)) {
      assert.ok(!operationIds.has(operation.operationId));
      operationIds.add(operation.operationId);
      for (const [, name] of path.matchAll(/\{(\w+)\}/g)) {
        assert.ok(operation.parameters.some(p => p.name === name && p.in === 'path' && p.required));
      }
      assert.ok(Object.keys(operation.responses).some(status => status.startsWith('2')));
      if (method === 'post') {
        const key = operation.parameters?.find(p => p.name === 'Idempotency-Key');
        if (['registerStore', 'voteStoreMenu'].includes(operation.operationId)) {
          assert.equal(key, undefined);
        } else {
          assert.equal(key?.required, operation.operationId !== 'proposeStoreMenu', path);
        }
      }
    }
  }
  assert.deepEqual(api.components.schemas.ReviewRequest.properties.stars, {
    type: 'integer', minimum: 1, maximum: 5,
  });
  assert.ok(api.components.schemas.ReviewRequest.required.includes('foodUploadId'));
  assert.equal(api.components.schemas.ReviewRequest.properties.foodUploadId.type, 'string');
  assert.equal(api.components.schemas.ReviewRequest.additionalProperties, false);
  assert.equal(api.components.schemas.Review.properties.paidKrw, undefined);
  assert.equal(api.components.schemas.Review.properties.receiptUploadId, undefined);
  assert.ok(api.paths['/search/naver']);
  assert.ok(api.paths['/search']);
});

test('Core SQL constraints, retries, original activity date and spending', async t => {
  const db = new PGlite();
  t.after(() => db.close());
  await db.exec(sql);

  const id = async (query, params) => (await db.query(query, params)).rows[0].id;
  const member = await id("insert into members (nickname) values ('테스트') returning id");
  const other = await id("insert into members (nickname) values ('다른 회원') returning id");
  const store = await id("insert into stores (name,address,origin) values ('가게 1','주소 1','user_observed') returning id");
  const secondStore = await id("insert into stores (name,address,origin) values ('가게 2','주소 2','admin_observed') returning id");
  await assert.rejects(db.query("insert into stores (name,address,origin) values ('외부','주소','naver_search')"), {code:'23514'});
  const menu = await id("insert into menus (store_id,name) values ($1,'제육볶음') returning id", [store]);
  const secondMenu = await id("insert into menus (store_id,name) values ($1,'순두부') returning id", [secondStore]);
  let sequence = 0;
  const makePhoto = (owner = member) => {
    sequence += 1;
    return id("insert into food_assets (member_id,storage_key,sha256) values ($1,$2,$3) returning id",
      [owner, 'ready/' + sequence, sequence.toString(16).padStart(64,'0')]);
  };
  const makeVisit = (day = '2026-12-11', verification = 'general', paid = null) => id(
    "insert into visits (member_id,store_id,recorded_date,activity_date,verification,paid_krw) values ($1,$2,$3,$3,$4,$5) returning id",
    [member,store,day,verification,paid]);
  const makeReview = (visit, photo, stars = 5, menuId = menu) => id(
    "insert into reviews (visit_id,member_id,store_id,menu_id,food_asset_id,stars,visibility) values ($1,$2,$3,$4,$5,$6,'private') returning id",
    [visit,member,store,menuId,photo,stars]);
  const award = async (visit, owner = member) => (
    await db.query('select * from award_visit_xp($1,$2)',[visit,owner])
  ).rows[0];

  const visit = await makeVisit(undefined, 'general', 18000);
  const photo = await makePhoto();
  await t.test('photo cardinality, ownership, rating bounds and menu relationship', async () => {
    await assert.rejects(makeReview(visit, null), {code:'23502'});
    await assert.rejects(makeReview(visit, photo, 0), {code:'23514'});
    await assert.rejects(makeReview(visit, photo, 6), {code:'23514'});
    await assert.rejects(makeReview(visit, photo, '4.5'), {code:'22P02'});
    await assert.rejects(makeReview(visit, photo, 5, secondMenu), {code:'23503'});
    await assert.rejects(makeReview(visit, await makePhoto(other)), {code:'23503'});
    await assert.rejects(db.query("insert into food_assets (member_id,storage_key,sha256) values ($1,'duplicate',$2)", [other, '1'.padStart(64,'0')]), {code:'23505'});
  });

  let firstReview;
  let secondReview;
  await t.test('additional review, retry, deletion and upgrade credit only once', async () => {
    firstReview = await makeReview(visit, photo);
    assert.deepEqual(await award(visit), {granted:40,status:'awarded'});
    secondReview = await makeReview(visit, await makePhoto(), 1);
    assert.deepEqual(await award(visit), {granted:0,status:'already_awarded'});
    await assert.rejects(award(visit,other),{code:'P0002'});
    await db.query('update reviews set deleted_at=now() where id=$1',[firstReview]);
    await assert.rejects(makeReview(visit,photo),{code:'23505'});
    await makeReview(visit,await makePhoto());
    assert.deepEqual(await award(visit), {granted:0,status:'already_awarded'});
    await db.query("update visits set verification='verified' where id=$1",[visit]);
    assert.deepEqual(await award(visit), {granted:10,status:'awarded'});
    assert.deepEqual(await award(visit), {granted:0,status:'already_awarded'});
  });

  await t.test('monthly totals count a visit once even with two active reviews', async () => {
    const result = await db.query("select visits::int, visits_with_amount::int, paid_krw::int from monthly_spend where member_id=$1", [member]);
    assert.deepEqual(result.rows,[{visits:1,visits_with_amount:1,paid_krw:18000}]);
    assert.ok(secondReview);
  });

  await t.test('sixth visit saves normally; a different activity day uses its own limit', async () => {
    for(let index=0;index<5;index+=1){
      const next=await makeVisit(undefined,'verified');
      await makeReview(next,await makePhoto());
      const result=await award(next);
      assert.deepEqual(result,index<4 ? {granted:50,status:'awarded'} : {granted:0,status:'daily_limit'});
    }
    const total=await db.query('select sum(delta)::int as xp from visit_xp_ledger');
    assert.equal(total.rows[0].xp,250);
    const otherDay=await makeVisit('2026-12-10','pending');
    await makeReview(otherDay,await makePhoto());
    assert.deepEqual(await award(otherDay),{granted:0,status:'ineligible'});
    await db.query("update visits set verification='verified' where id=$1",[otherDay]);
    assert.deepEqual(await award(otherDay),{granted:50,status:'awarded'});
    const slot=await db.query('select slot, activity_date::text as day from visit_xp_slots where visit_id=$1',[otherDay]);
    assert.deepEqual(slot.rows,[{slot:1,day:'2026-12-10'}]);
  });
});
