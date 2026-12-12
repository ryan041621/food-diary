import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {createHmac} from 'node:crypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test('Supabase visit RPC scopes reads and idempotent writes to the authenticated subject', async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select current_setting('test.subject')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar']) {
    await db.exec(await readFile(new URL('../db/' + name + '.sql',import.meta.url),'utf8'));
  }
  await db.exec(await pendingSql());
  const {rows:[store]} = await db.query("insert into food_diary.stores(name,address,origin) values ('테스트','서울','admin_observed') returning id");
  const sql = "select public.food_diary_create_visit($1,'2026-12-11',$2,'test-request-key-01') as visit";
  const recent = () => db.query('select public.food_diary_recent_visits() as visits');
  await db.exec('set role anon');
  await assert.rejects(recent(), {code:'42501'});
  await assert.rejects(db.query(sql,[store.id,5000]), {code:'42501'});
  await db.exec('set role authenticated');
  const subject = () => db.query("select set_config('test.subject',$1,false)",[crypto.randomUUID()]);
  await subject();
  const register = (name,address) => db.query('select public.food_diary_register_store($1,$2) as store',[name,address]);
  const propose = name => db.query('select public.food_diary_propose_menu($1,$2) as catalog',[store.id,name]);
  const catalog = await propose('Soup');
  assert.equal(catalog.rows[0].catalog.submitted[0].name,'Soup');
  assert.deepEqual(catalog.rows[0].catalog.menus, []);
  assert.deepEqual((await propose(' soup ')).rows, catalog.rows);
  await assert.rejects(propose(' '), {code:'PT400'});
  const candidate = catalog.rows[0].catalog.submitted[0].id;
  const review = (id, approve) => db.query('select food_diary.review_menu_candidate($1,$2) as id', [id,approve]);
  await assert.rejects(review(candidate,true), {code:'42501'});
  const rejected = (await propose('Unconfirmed')).rows[0].catalog.submitted.find(m => m.name === 'Unconfirmed');
  await db.exec('reset role');
  const approved = await review(candidate,true);
  assert.deepEqual((await review(candidate,true)).rows, approved.rows);
  await assert.rejects(review(candidate,false), /already reviewed/);
  assert.equal((await review(rejected.id,false)).rows[0].id, null);
  await db.exec('set role authenticated');
  const reviewed = (await propose('Soup')).rows[0].catalog;
  assert.deepEqual(reviewed.submitted, []);
  assert.equal(reviewed.reviewed.length, 2);
  assert.deepEqual(reviewed.menus, [{id:approved.rows[0].id, name:'Soup', prices:[]}]);
  const proposePrice = (amount, key) => db.query('select public.food_diary_propose_menu_price($1,$2,$3,$4) as catalog',[store.id,'Soup',amount,key]);
  for (const amount of [5000,6500]) {
    const key = 'price-proposal-key-' + amount;
    const result = await proposePrice(amount, key);
    assert.deepEqual((await proposePrice(amount,key)).rows, result.rows);
    await assert.rejects(proposePrice(amount + 1,key), {code:'PT409'});
    assert.equal(result.rows[0].catalog.submitted[0].priceKrw, amount);
    await db.exec('reset role');
    await review(result.rows[0].catalog.submitted[0].id,true);
    await db.exec('set role authenticated');
  }
  const prices = (await propose('Soup')).rows[0].catalog.menus[0].prices;
  assert.deepEqual(prices.map(entry => entry.krw), [6500,5000]);
  const searchMenu = async term => (await db.query('select public.food_diary_search_stores($1) as result',[term])).rows[0].result.stores;
  assert.equal((await searchMenu('6,500원'))[0].menu,'Soup');
  assert.equal((await searchMenu('soup'))[0].price,6500);
  assert.deepEqual(await searchMenu('5000'),[]);
  const pending = (await propose('Pasta')).rows[0].catalog.submitted[0].id;
  const vote = (id, agrees) => db.query('select public.food_diary_vote_menu($1,$2,$3) as result',[store.id,id,agrees]);
  await assert.rejects(vote(pending,true),{code:'PT403'});
  assert.deepEqual(await searchMenu('Pasta'),[]);
  const registered = await register(' Cafe ', 'Busan');
  assert.deepEqual((await register('CAFE',' Busan ')).rows, registered.rows);
  assert.equal((await register('테스트','서울')).rows[0].store.id, store.id);
  await assert.rejects(register(' ','Busan'), {code:'PT400'});
  const {rows:[first]} = await db.query(sql,[store.id,5000]);
  const owner = (await db.query("select current_setting('test.subject') as id")).rows[0].id;
  const secret = 'f'.repeat(64);
  const photo = crypto.randomUUID();
  const sign = (id,hash) => createHmac('sha256',secret).update([owner,id,hash].join(':')).digest('hex');
  const save = async ({id=photo, hash='a'.repeat(64), proof=sign(id,hash), stars=4, menu=approved.rows[0].id}={}) =>
    (await db.query('select public.food_diary_save_review($1,$2,$3,$4,$5,$6,$7,$8,$9) as r',
      [first.visit.id,menu,id,hash,proof,stars,'good','private',id])).rows[0].r;
  const reviews = async () => (await db.query('select public.food_diary_visit_reviews($1) as r',[first.visit.id])).rows[0].r;
  await assert.rejects(save(),{code:'PT503'});
  await db.exec('reset role');
  await db.query('insert into food_diary.photo_signing(secret) values ($1)',[secret]);
  await db.exec('set role authenticated');
  await assert.rejects(db.query('select secret from food_diary.photo_signing'),{code:'42501'});
  await assert.rejects(save({proof:'bad'}),{code:'PT403'});
  await assert.rejects(save({menu:crypto.randomUUID()}),{code:'PT400'});
  for (const stars of [0,2.5,6]) await assert.rejects(save({stars}),{code:'PT400'});
  const saved = await save();
  assert.equal(saved.xpGranted,40);
  assert.deepEqual(await save(),saved);
  await assert.rejects(save({stars:5}),{code:'PT409'});
  await assert.rejects(save({id:crypto.randomUUID()}),{code:'PT409'});
  assert.equal((await save({id:crypto.randomUUID(),hash:'b'.repeat(64)})).xpGranted,0);
  assert.equal((await reviews()).items.length,2);
  const change = action => db.query('select public.food_diary_change_review($1,$2)',[saved.id,action]);
  await change('public');
  assert.equal((await reviews()).items.find(r=>r.id===saved.id).visibility,'public');
  await subject();
  assert.equal(await reviews(),null);
  await assert.rejects(change('delete'),{code:'PT404'});
  await assert.rejects(save(),{code:'PT403'});
  await db.query("select set_config('test.subject',$1,false)",[owner]);
  await change('delete');
  assert.equal((await reviews()).items.length,1);
  assert.equal((await save({id:crypto.randomUUID(),hash:'c'.repeat(64)})).xpGranted,0);
  assert.equal((await recent()).rows[0].visits.items[0].id, first.visit.id);
  const search = await db.query('select public.food_diary_search_stores($1) as result', ['서울']);
  assert.deepEqual(search.rows[0].result.stores, [{id:store.id, name:'테스트', address:'서울'}]);
  assert.equal((await recent()).rows[0].visits.items[0].storeName, '테스트');
  assert.deepEqual((await db.query(sql,[store.id,5000])).rows[0], first);
  await assert.rejects(db.query(sql,[store.id,8000]), {code:'PT409'});
  const today = "(now() at time zone 'Asia/Seoul')::date";
  const before = (await recent()).rows[0].visits.monthSummary;
  await db.query(`select public.food_diary_create_visit($1,${today},case when n = 1 then null else 10 end,
    'summary-request-key-' || n) from generate_series(1,22) n`, [store.id]);
  const after = (await recent()).rows[0].visits;
  assert.equal(after.items.length, 20);
  assert.equal(after.monthSummary.paidKrw, before.paidKrw + 210);
  assert.equal(after.monthSummary.visitCount, before.visitCount + 22);
  assert.equal(after.monthSummary.withAmount, before.withAmount + 21);
  for (const [key, date, amount] of [['a','1901-12-31',19],['b','1902-01-01',null],['c','1902-01-31',25]]) {
    await db.query('select public.food_diary_create_visit($1,$2,$3,$4)',
      [store.id,date,amount,'history-test-key-' + key]);
  }
  const calendar = async month => (await db.query('select public.food_diary_calendar($1) as data',[month])).rows[0].data.items;
  await assert.rejects(calendar('2026-13'), {code:'PT400'});
  assert.equal((await calendar(before.month)).length, after.monthSummary.visitCount);
  assert.deepEqual((await calendar('1902-01')).map(item => item.paidKrw), [25,null]);
  const history = (await recent()).rows[0].visits.previousMonths;
  assert.deepEqual(history.slice(-2), [
    {month:'1902-01', paidKrw:25, visitCount:2, withAmount:1},
    {month:'1901-12', paidKrw:19, visitCount:1, withAmount:1}
  ]);
  await subject();
  assert.deepEqual(await calendar('1902-01'), []);
  const queue = (await db.query('select public.food_diary_store_menus($1) as catalog',[store.id])).rows[0].catalog.toVerify;
  assert.deepEqual(queue,[{id:pending,name:'Pasta',priceKrw:null}]);
  await assert.rejects(vote(candidate,true),{code:'PT409'});
  assert.deepEqual((await vote(pending,false)).rows[0].result.toVerify,[]);
  await vote(pending,false);
  await assert.rejects(vote(pending,true),{code:'PT409'});
  await db.exec('reset role');
  assert.equal((await db.query('select count(*)::int as n from food_diary.menu_votes')).rows[0].n,1);
  await db.exec('set role authenticated');
  assert.deepEqual((await db.query('select public.food_diary_store_menus($1) as catalog',[store.id])).rows[0].catalog.submitted, []);
  assert.deepEqual((await recent()).rows[0].visits.previousMonths, []);
  assert.equal((await recent()).rows[0].visits.monthSummary.visitCount, 0);
  assert.deepEqual((await recent()).rows[0].visits.items, []);
  assert.equal((await db.query('select public.food_diary_visit($1) as visit',[first.visit.id])).rows[0].visit,null);
  assert.notEqual((await db.query(sql,[store.id,5000])).rows[0].visit.id,first.visit.id);
});
