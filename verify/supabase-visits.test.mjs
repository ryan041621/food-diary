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
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar']) {
    await db.exec(await readFile(new URL('../db/' + name + '.sql',import.meta.url),'utf8'));
  }
  await db.exec(await pendingSql());
  const {rows:[store]} = await db.query("insert into food_diary.stores(name,address,origin) values ('테스트','서울','admin_observed') returning id");
  const sql = "select public.food_diary_create_visit($1,'2026-12-11',$2,'test-request-key-01') as visit";
  const recent = () => db.query('select public.food_diary_recent_visits() as visits');
  const progress = async () => (await db.query('select public.food_diary_progress() as p')).rows[0].p;
  const levels = await db.query('select food_diary.level_for_xp(n) as lvl from unnest(array[0,50,51,203,204,10000000]) n');
  assert.deepEqual(levels.rows.map(r=>r.lvl),[1,1,2,2,3,100]);
  await db.exec('set role anon');
  await assert.rejects(recent(), {code:'42501'});
  await assert.rejects(progress(),{code:'42501'});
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
  assert.deepEqual(reviewed.menus, [{id:approved.rows[0].id, name:'Soup', average:null, prices:[]}]);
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
  const profile = async () => (await db.query('select public.food_diary_profile() as p')).rows[0].p;
  const put = async (name,food=null,region=null) =>
    (await db.query('select public.food_diary_put_profile($1,$2,$3,null) as p',[name,food,region])).rows[0].p;
  assert.deepEqual(await profile(),{needsNickname:true});
  for(const bad of [' ',null,'x'.repeat(31),'name\n']) await assert.rejects(put(bad),{code:'PT400'});
  await assert.rejects(put('A','x'.repeat(81)),{code:'PT400'});
  const details = {id:owner,nickname:'기록가',favoriteFood:'냉면',activityRegion:'서울'};
  assert.deepEqual(await put(' 기록가 ','냉면','서울'),details);
  assert.deepEqual(await put('기록가','냉면','서울'),details);
  assert.deepEqual(await profile(),details);
  assert.deepEqual(await put('여행자'),{id:owner,nickname:'여행자'});
  assert.equal((await recent()).rows[0].visits.items[0].id,first.visit.id);
  const secret = 'f'.repeat(64);
  const photo = crypto.randomUUID();
  const sign = (id,hash) => createHmac('sha256',secret).update([owner,id,hash].join(':')).digest('hex');
  const save = async ({id=photo, hash='a'.repeat(64), proof=sign(id,hash), stars=4, menu=approved.rows[0].id}={}) =>
    (await db.query('select public.food_diary_save_review($1,$2,$3,$4,$5,$6,$7,$8,$9) as r',
      [first.visit.id,menu,id,hash,proof,stars,'good','private',id])).rows[0].r;
  const reviews = async () => (await db.query('select public.food_diary_visit_reviews($1) as r',[first.visit.id])).rows[0].r;
  await assert.rejects(save(),{code:'PT503'});
  await db.exec('reset role');
  const visitDate = await db.query("select activity_date = (now() at time zone 'Asia/Seoul')::date as correct from food_diary.visits where id=$1",[first.visit.id]);
  assert.equal(visitDate.rows[0].correct,true);
  await db.query("update food_diary.visits set activity_date='1900-01-01' where id=$1",[first.visit.id]);
  await db.query('insert into food_diary.photo_signing(secret) values ($1)',[secret]);
  await db.exec('set role authenticated');
  await assert.rejects(db.query('select secret from food_diary.photo_signing'),{code:'42501'});
  await assert.rejects(save({proof:'bad'}),{code:'PT403'});
  await assert.rejects(save({menu:crypto.randomUUID()}),{code:'PT400'});
  for (const stars of [0,2.5,6]) await assert.rejects(save({stars}),{code:'PT400'});
  const calendar = async month => (await db.query('select public.food_diary_calendar($1) as data',[month])).rows[0].data.items;
  const photoOwner = async () => (await db.query('select public.food_diary_photo_owner($1) as owner',[photo])).rows[0].owner;
  assert.equal(await photoOwner(),null);
  const saved = await save();
  assert.equal(await photoOwner(),owner);
  assert.equal(saved.xpGranted,40);
  assert.equal(saved.missionXp,10);
  const growth = await progress();
  assert.equal(growth.xp,50);
  assert.deepEqual(growth.badges,['첫 음식 기록']);
  assert.equal(growth.title,null);
  assert.equal(growth.nextLevelXp,51);
  assert.equal(growth.todaySlotsUsed,1);
  assert.deepEqual(growth.missions.map(m=>m.current),[1,1,1]);
  assert.deepEqual(await save(),saved);
  await assert.rejects(save({stars:5}),{code:'PT409'});
  await assert.rejects(save({id:crypto.randomUUID()}),{code:'PT409'});
  assert.equal((await save({id:crypto.randomUUID(),hash:'b'.repeat(64)})).xpGranted,0);
  assert.equal((await reviews()).items.length,2);
  assert.deepEqual(await progress(),growth);
  const diary = await calendar('2026-12');
  assert.equal(diary.length,1);
  assert.equal(diary[0].paidKrw,5000);
  assert.equal(diary[0].reviews.length,2);
  assert.deepEqual(diary[0].reviews.find(r=>r.foodUploadId===photo),{menuName:'Soup',stars:4,foodUploadId:photo});
  const change = action => db.query('select public.food_diary_change_review($1,$2)',[saved.id,action]);
  const ratings = async () => (await db.query('select public.food_diary_store_menus($1) as catalog',[store.id])).rows[0].catalog;
  assert.equal((await ratings()).storeAverage,null);
  await change('public');
  assert.equal((await ratings()).storeAverage,4);
  assert.equal((await ratings()).menus[0].average,4);
  await db.exec('reset role');
  const other = (await db.query("insert into food_diary.menus(store_id,name) values($1,'Toast') returning id",[store.id])).rows[0];
  await db.exec('set role authenticated');
  const extra = await save({id:crypto.randomUUID(),hash:'d'.repeat(64),menu:other.id,stars:1});
  await db.query("select public.food_diary_change_review($1,'public')",[extra.id]);
  const separate = await ratings();
  assert.equal(separate.storeAverage,2.5);
  assert.equal(separate.menus.find(m=>m.id===other.id).average,1);
  assert.equal(separate.menus.find(m=>m.name==='Soup').average,4);
  await db.query("select public.food_diary_change_review($1,'delete')",[extra.id]);
  await change('private');
  assert.equal((await ratings()).menus[0].average,null);
  await change('public');
  assert.equal((await reviews()).items.find(r=>r.id===saved.id).visibility,'public');
  await subject();
  assert.equal(await reviews(),null);
  assert.deepEqual(await profile(),{needsNickname:true});
  const secondProfile = await put('새 회원');
  assert.notEqual(secondProfile.id,owner);
  assert.deepEqual(await profile(),secondProfile);
  const feed = async (id=null,q='',cursor=null) => (await db.query(
    'select public.food_diary_feed($1,null,$2,$3) as feed',[id,cursor,q])).rows[0].feed;
  const block = (id,on) => db.query('select public.food_diary_block($1,$2)',[id,on]);
  const publicItem = (await feed()).items[0];
  assert.equal(publicItem.id,saved.id);
  assert.equal(publicItem.nickname,'여행자');
  assert.equal((await feed(null,'여행')).items.length,1);
  assert.equal((await feed(null,'no match')).items.length,0);
  for(const key of ['paidKrw','visitId','activityRegion','favoriteFood','recordedDate','storageKey'])
    assert.ok(!(key in publicItem));
  await assert.rejects(feed(null,'','bad'),{code:'PT400'});
  await assert.rejects(block(secondProfile.id,true),{code:'PT400'});
  const react = (kind,on) => db.query('select public.food_diary_react($1,$2,$3)',[kind,kind==='like'?saved.id:owner,on]);
  const comments = async () => (await db.query('select public.food_diary_comments($1,null) as result',[saved.id])).rows[0].result.items;
  const comment = async body => (await db.query("select public.food_diary_comment($1,$2,'test-comment-key-01') as result",[saved.id,body])).rows[0].result;
  const report = async reason => (await db.query("select public.food_diary_report('review',$1,$2,'test-report-key-01') as result",[saved.id,reason])).rows[0].result;
  await assert.rejects(comment(' '),{code:'PT400'});
  const reply = await comment('맛있겠어요');
  assert.deepEqual(await comment('맛있겠어요'),reply);
  assert.deepEqual(await comments(),[reply]);
  await assert.rejects(comment('changed'),{code:'PT409'});
  const receipt = await report('spam');
  assert.equal(receipt.status,'pending');
  assert.deepEqual(await report('spam'),receipt);
  await assert.rejects(report('changed'),{code:'PT409'});
  await assert.rejects(db.query('select * from food_diary.reports'),{code:'42501'});
  for (const enabled of [true,true,false,true]) {
    await react('like',enabled);
    await react('follow',enabled);
    const item=(await feed(saved.id)).items[0];
    assert.equal(item.following,enabled);
    assert.equal(item.liked,enabled);
    assert.equal(item.likeCount,Number(enabled));
  }
  await block(owner,true);
  await block(owner,true);
  assert.deepEqual((await feed()).items,[]);
  assert.deepEqual((await feed(saved.id)).items,[]);
  await assert.rejects(react('like',true),{code:'PT404'});
  await assert.rejects(react('follow',true),{code:'PT404'});
  await assert.rejects(comments(),{code:'PT404'});
  await assert.rejects(comment('맛있겠어요'),{code:'PT404'});
  const blocked = await db.query('select public.food_diary_blocks() as list');
  assert.deepEqual(blocked.rows[0].list.items,[{id:owner,nickname:'여행자'}]);
  await block(owner,false);
  assert.equal((await feed(saved.id)).items[0].following,false);
  assert.equal((await feed(saved.id)).items[0].likeCount,0);
  assert.equal((await feed(saved.id)).items.length,1);
  await db.exec('reset role');
  await db.query("update food_diary.reviews set hidden_at=now() where id=$1",[saved.id]);
  assert.deepEqual((await feed(saved.id)).items,[]);
  assert.equal((await ratings()).storeAverage,null);
  await db.query("update food_diary.reviews set hidden_at=null where id=$1",[saved.id]);
  await db.exec("set test.subject=''; set role anon");
  assert.equal((await feed()).items.length,1);
  await assert.rejects(block(owner,true),{code:'42501'});
  assert.deepEqual(await comments(),[reply]);
  await assert.rejects(comment('test'),{code:'42501'});
  await db.exec("set role authenticated");
  const asMember = id=>db.query("select set_config('test.subject',$1,false)",[id]);
  await asMember(owner);
  await block(secondProfile.id,true);
  assert.deepEqual(await comments(),[]);
  await asMember(secondProfile.id);
  assert.deepEqual((await feed(saved.id)).items,[]);
  await asMember(owner);
  await block(secondProfile.id,false);
  await change('private');
  assert.deepEqual((await feed(saved.id)).items,[]);
  await change('public');
  await asMember(secondProfile.id);
  assert.equal((await progress()).xp,0);
  assert.equal((await progress()).todaySlotsUsed,0);
  assert.deepEqual(await calendar('2026-12'),[]);
  assert.equal(await photoOwner(),null);
  await assert.rejects(change('delete'),{code:'PT404'});
  await assert.rejects(save(),{code:'PT403'});
  await db.query("select set_config('test.subject',$1,false)",[owner]);
  await change('delete');
  await assert.rejects(comments(),{code:'PT404'});
  assert.deepEqual((await feed(saved.id)).items,[]);
  assert.equal((await ratings()).storeAverage,null);
  assert.equal(await photoOwner(),null);
  const remaining = (await calendar('2026-12'))[0].reviews;
  assert.equal(remaining.length,1);
  assert.notEqual(remaining[0].foodUploadId,photo);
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
  // Fixed dates keep period checks independent of the runner clock. 2024-01-01 was a Monday.
  await db.exec('reset role');
  await db.query(`with photos as (
    insert into food_diary.food_assets(member_id,storage_key,sha256)
      select $1,n::text,lpad(n::text,64,'0') from generate_series(1,10) n returning id,storage_key
    )
    insert into food_diary.reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,visibility,created_at)
      select $1,$2,$3,$4,id,4,'private',timestamptz '2023-12-31 15:00:00+00' + (storage_key::int-1)*interval '1 day'
      from photos`,[owner,store.id,first.visit.id,approved.rows[0].id]);
  const missions = async date => (await db.query(
    'select progress from food_diary.record_missions($1,$2) order by target',[owner,date])).rows.map(r=>r.progress);
  assert.deepEqual(await missions('2023-12-31'),[0,0,0]);
  assert.deepEqual(await missions('2024-01-07'),[1,3,7]);
  assert.deepEqual(await missions('2024-01-08'),[1,1,8]);
  assert.deepEqual(await missions('2024-01-10'),[1,3,10]);
  assert.deepEqual(await missions('2024-02-01'),[0,0,0]);
  const credit = async () => (await db.query("select food_diary.credit_record_missions($1,'2024-01-10') as xp",[owner])).rows[0].xp;
  assert.equal(await credit(),310);
  assert.equal(await credit(),0);
  await db.query("select set_config('test.subject',$1,false)",[owner]);
  assert.equal((await progress()).xp,360);
  assert.deepEqual((await progress()).badges,['첫 음식 기록','한 주 3일','한 달 10일']);
  assert.equal((await progress()).title,'한 달의 기록가');
  await db.query("insert into food_diary.visit_xp_ledger(visit_id,event_type,delta) values ($1,'revoked',-40)",[first.visit.id]);
  assert.equal((await progress()).xp,320);
  await db.query(`with photos as (
    insert into food_diary.food_assets(member_id,storage_key,sha256)
    select $1,'page-' || n,lpad(n::text,64,'0') from generate_series(100,120) n returning id
  )
  insert into food_diary.reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,visibility)
    select $1,$2,$3,$4,id,4,'public' from photos`,[owner,store.id,first.visit.id,approved.rows[0].id]);
  const page1 = await feed();
  assert.equal(page1.items.length,20);
  assert.ok(page1.nextCursor);
  const page2 = await feed(null,'',page1.nextCursor);
  assert.equal(page2.items.length,1);
  assert.equal(page2.nextCursor,null);
  assert.equal(new Set([...page1.items,...page2.items].map(r=>r.id)).size,21);
  assert.equal((await progress()).todaySlotsUsed,1);
});
