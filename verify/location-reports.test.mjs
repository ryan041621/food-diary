import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import {hostedFixture} from './hosted-fixture.mjs';

// DEV-102 · QA-139: ‘위치가 달라요’는 알림만 남기고 등록은 그대로 된다. 운영자가 위치를 저장하면 알림이 빠진다.
test('wrong-location reports reach moderators without blocking registration', async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  const file = name => readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8');
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar']) await db.exec(await file(name));
  await db.exec(await pendingSql());
  await db.exec(await file('phase2'));
  const token = 'cd'.repeat(32);
  await db.exec((await file('photo-pilot')).replace(/[a-f0-9]{64}/,createHash('sha256').update(token).digest('hex')));
  for (const name of ['diary-update','review-tags','nearby','guest-search','store-location-candidates','retention','ui-improvements'])
    await db.exec(await file(name));
  const sql = await file('location-reports');
  await db.exec(sql);
  await db.exec(sql); // 재실행 안전
  const one = async (q,p=[]) => Object.values((await db.query(q,p)).rows[0] ?? {x:null})[0];
  const [a,b,mod] = [1,2,3].map(() => crypto.randomUUID());
  await db.query("insert into members(id,nickname,profile_completed) values($1,'a',true),($2,'b',true),($3,'m',true)",[a,b,mod]);
  await db.query("insert into staff values($1,'moderator')",[mod]);
  const {call} = await hostedFixture(t,()=>db,a,token);
  const register = (body,user=a) => call('stores','POST',{name:'한옥집',address:'서울 금천구 시흥대로141길 71',...body},user);

  // 공공데이터 위치가 아니면 알릴 수 없다
  assert.equal((await register({lat:37.476,lng:126.897,fromPublic:false,wrongLocation:true})).status,400);
  assert.equal((await register({lat:37.476,lng:126.897,fromPublic:true,wrongLocation:'yes'})).status,400);
  // 알려도 등록은 그대로 된다
  const saved = await register({lat:37.476078,lng:126.897673,fromPublic:true,wrongLocation:true});
  assert.equal(saved.status,200);
  const store = await saved.json();
  assert.equal(store.locationCandidate,true);
  assert.equal((await register({lat:37.4761,lng:126.8977,fromPublic:true},b)).status,200);
  assert.equal(await one('select count(*)::int from store_location_candidates where wrong_reported'),1);

  const get = async (path,user=mod) => (await call(path,'GET',undefined,user)).json();
  assert.deepEqual(await get('admin/location-reports'),
    {items:[{id:store.id,name:'한옥집',address:'서울 금천구 시흥대로141길 71',reports:1}]});
  assert.equal((await get('admin/pending')).locations,1);
  assert.equal((await call('admin/location-reports','GET',undefined,a)).status,403);
  assert.equal((await call('admin/location-reports','GET',undefined,null)).status,401);
  const location = await get('admin/store-locations/'+store.id);
  assert.equal(location.candidate.wrongReports,1);

  // 운영자가 위치를 저장하면 알림이 빠지고, 그 뒤 새 알림만 다시 센다
  await one("select set_config('test.subject',$1,false)",[mod]);
  await one("select public.food_diary_set_location($1,0,37.47612,126.89771,'서울특별시','금천구','독산동','간판 확인')",[store.id]);
  assert.deepEqual(await get('admin/location-reports'),{items:[]});
  assert.equal((await get('admin/pending')).locations,0);
  assert.equal(await one('select count(*)::int from store_locations'),1);
  assert.equal((await register({lat:37.4762,lng:126.8978,fromPublic:true,wrongLocation:true},b)).status,200);
  assert.equal((await get('admin/location-reports')).items[0].reports,1);
});
