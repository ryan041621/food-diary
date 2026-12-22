import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

// DEV-095 · QA-131: 바로 등록 좌표는 후보로만 저장되고 위치 인증용 좌표에는 쓰지 않는다.
test('direct registration keeps a map-confirmed point only as a reviewable candidate', async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar'])
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  await db.exec(await pendingSql());
  for (const name of ['guest-search','phase2','photo-pilot','diary-update','nearby','review-tags'])
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  const sql = await readFile(new URL('../db/store-location-candidates.sql',import.meta.url),'utf8');
  await db.exec(sql);
  await db.exec(sql); // 재실행 안전
  const one = async (q,args=[]) => Object.values((await db.query(q,args)).rows[0])[0];
  const member = name => one('insert into members(nickname,profile_completed) values($1,true) returning id',[name]);
  const author = await member('author'), other = await member('other'), mod = await member('mod');
  await db.query("insert into staff values($1,'moderator')",[mod]);
  const as = id => one("select set_config('test.subject',$1,false)",[id]);
  const at = (lat,lng,pub=true,name='한옥집',address='서울 금천구 시흥대로141길 71') =>
    one('select public.food_diary_register_store_at($1,$2,$3,$4,$5)',[name,address,lat,lng,pub]);

  await as('');
  await assert.rejects(at(37.47,126.89),{code:'PT401'});
  await as(author);
  for (const [lat,lng] of [[null,126.89],[37.47,null],[32.9,126.89],[37.47,132.1]])
    await assert.rejects(at(lat,lng),{code:'PT400'});
  await assert.rejects(one('select public.food_diary_register_store_at($1,$2,$3,$4,null)',['A','B',37.4,126.9]),{code:'PT400'});
  assert.equal(await one('select count(*)::int from stores'),0);

  const saved = await at(37.476078,126.897673);
  assert.equal(saved.locationCandidate,true);
  assert.equal(saved.name,'한옥집');
  // 같은 회원이 다시 등록하면 자기 후보만 갱신, 다른 회원은 별도 후보
  const again = await at(37.4761,126.8977,false);
  assert.equal(again.id,saved.id);
  await as(other);
  await at(37.4762,126.8978,true);
  assert.equal(await one('select count(*)::int from store_location_candidates'),2);
  // 위치 인증·주변 검색에 쓰는 확정 좌표에는 들어가지 않는다
  assert.equal(await one('select count(*)::int from store_locations'),0);

  // 작성자 비공개, 최신 후보와 개수만 검토자에게
  await assert.rejects(one('select public.food_diary_location($1)',[saved.id]),{code:'PT403'});
  await as(mod);
  const loc = await one('select public.food_diary_location($1)',[saved.id]);
  assert.deepEqual({...loc.candidate,createdAt:undefined},
    {latitude:37.4762,longitude:126.8978,fromPublic:true,count:2,createdAt:undefined});
  assert.equal(loc.version,0);
  assert.ok(!JSON.stringify(loc).includes(author) && !JSON.stringify(loc).includes(other));

  // 직접 테이블 접근 불가
  await db.exec('set role authenticated');
  await assert.rejects(db.query('select * from food_diary.store_location_candidates'),{code:'42501'});
  await db.exec('reset role');
});
