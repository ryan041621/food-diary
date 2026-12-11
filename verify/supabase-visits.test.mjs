import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test('Supabase visit RPC scopes reads and idempotent writes to the authenticated subject', async t => {
  const db = new PGlite();
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select current_setting('test.subject')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store']) {
    await db.exec(await readFile(new URL('../db/' + name + '.sql',import.meta.url),'utf8'));
  }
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
  const registered = await register(' Cafe ', 'Busan');
  assert.deepEqual((await register('CAFE',' Busan ')).rows, registered.rows);
  assert.equal((await register('테스트','서울')).rows[0].store.id, store.id);
  await assert.rejects(register(' ','Busan'), {code:'PT400'});
  const {rows:[first]} = await db.query(sql,[store.id,5000]);
  assert.equal((await recent()).rows[0].visits.items[0].id, first.visit.id);
  const search = await db.query('select public.food_diary_search_stores($1) as result', ['서울']);
  assert.deepEqual(search.rows[0].result.stores, [{id:store.id, name:'테스트', address:'서울'}]);
  assert.equal((await recent()).rows[0].visits.items[0].storeName, '테스트');
  assert.deepEqual((await db.query(sql,[store.id,5000])).rows[0], first);
  await assert.rejects(db.query(sql,[store.id,8000]), {code:'PT409'});
  await subject();
  assert.deepEqual((await recent()).rows[0].visits.items, []);
  assert.equal((await db.query('select public.food_diary_visit($1) as visit',[first.visit.id])).rows[0].visit,null);
  assert.notEqual((await db.query(sql,[store.id,5000])).rows[0].visit.id,first.visit.id);
});
