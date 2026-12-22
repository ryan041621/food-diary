import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {crc32,deflateSync} from 'node:zlib';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import {hostedFixture} from './hosted-fixture.mjs';

const block=(type,data)=>{
  const out=Buffer.alloc(12+data.length);
  out.writeUInt32BE(data.length);out.write(type,4);out.set(data,8);
  out.writeUInt32BE(crc32(out.subarray(4,-4)),out.length-4);
  return out;
};
let shade=0;
const png=()=>Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),
  block('IHDR',Buffer.from('00000001000000010806000000','hex')),
  block('IDAT',deflateSync(Buffer.from([0,++shade,2,3,255]))),block('IEND',Buffer.alloc(0))]);

// UI-055–067 · QA-133
test('typed menu reviews stay private until approval, with counts and sanction targets',async t=>{
  const db=new PGlite({extensions:{pgcrypto}});
  t.after(()=>db.close());
  const file=name=>readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8');
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for(const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar'])await db.exec(await file(name));
  await db.exec(await pendingSql());
  await db.exec(await file('phase2'));
  const token='ab'.repeat(32);
  await db.exec((await file('photo-pilot')).replace(/[a-f0-9]{64}/,createHash('sha256').update(token).digest('hex')));
  for(const name of ['diary-update','review-tags','nearby','guest-search','store-location-candidates','retention'])await db.exec(await file(name));
  const one=async(q,p=[])=>Object.values((await db.query(q,p)).rows[0]??{x:null})[0];
  const [a,b,mod]=[1,2,3].map(()=>crypto.randomUUID());
  await db.query("insert into members(id,nickname,profile_completed) values($1,'a',true),($2,'b',true),($3,'m',true)",[a,b,mod]);
  await db.query("insert into staff values($1,'moderator')",[mod]);
  const {call}=await hostedFixture(t,()=>db,a,token);
  const get=async(path,user=a)=>(await call(path,'GET',undefined,user)).json();
  const as=id=>one("select set_config('test.subject',$1,false)",[id]);
  await as(a);
  const store=await one("select public.food_diary_register_store('새 식당','서울 마포구 1')");
  const day=await one("select (now() at time zone 'Asia/Seoul')::date::text");
  const visit=await (await call('visits','POST',{storeId:store.id,recordedDate:day,paidKrw:9000})).json();
  const upload=async(user=a)=>{const id=crypto.randomUUID();
    assert.equal((await call('food-photos/'+id,'PUT',png(),user)).status,201);return id;};

  // Before the SQL runs the app gets no signal to offer the new controls.
  assert.equal((await get('visits/'+visit.id+'/reviews')).customMenu,undefined);
  assert.equal((await call('admin/pending','GET',undefined,mod)).status,503);
  const sql=await file('ui-improvements');
  await db.exec(sql);await db.exec(sql);
  assert.equal((await get('visits/'+visit.id+'/reviews')).customMenu,true);
  assert.equal((await get('visits/'+visit.id)).reviewCount,0);

  const body={visitId:visit.id,menuName:'  된장찌개 ',foodUploadId:await upload(),stars:4,visibility:'private',tags:['맛있어요']};
  for(const bad of [{visibility:'public'},{menuName:' '},{menuName:'x'.repeat(121)},{menuName:3},{menuId:crypto.randomUUID()}])
    assert.equal((await call('reviews','POST',{...body,...bad})).status,400,JSON.stringify(bad));
  assert.equal((await call('reviews','POST',body,null)).status,401);
  assert.equal((await call('reviews','POST',{...body,foodUploadId:await upload(b)},b)).status,404);
  const key={'idempotency-key':crypto.randomUUID()};
  const saved=await call('reviews','POST',body,a,key);
  assert.equal(saved.status,201);
  const review=await saved.json();
  assert.equal(review.xpGranted,40);
  assert.deepEqual(await (await call('reviews','POST',body,a,key)).json(),review);
  assert.equal((await call('reviews','POST',{...body,stars:5},a,key)).status,409);
  assert.equal((await call('reviews','POST',{...body,tags:[]},a,key)).status,409);
  assert.equal(await one('select count(*)::int from reviews'),1);

  const mine=(await get('visits/'+visit.id+'/reviews')).items[0];
  assert.deepEqual([mine.menuName,mine.menuPending,mine.visibility,mine.tags],['된장찌개',true,'private',['맛있어요']]);
  assert.equal((await get('visits?month='+day.slice(0,7))).items[0].reviews[0].menuName,'된장찌개');
  assert.equal((await get('visits/'+visit.id)).reviewCount,1);
  // The typed name never reaches the catalog, other members or staff.
  assert.equal(await one('select count(*)::int from menus'),0);
  assert.ok(!JSON.stringify(await get('stores/'+store.id+'/menus',b)).includes('된장찌개'));
  assert.deepEqual((await get('feed',null)).items,[]);
  const early=await call('reviews/'+review.id,'PATCH',{visibility:'public'});
  assert.equal(early.status,409);assert.equal((await early.json()).code,'MENU_PENDING');
  await assert.rejects(db.query("update reviews set visibility='public' where id=$1",[review.id]),{code:'23514'});
  assert.equal((await call('reviews/'+review.id,'PATCH',{stars:5,oldStars:4,body:'좋아요',oldBody:null})).status,200);

  // Approval links the review, after which it can be published.
  await as(b);
  await one("select public.food_diary_propose_menu($1,'된장찌개')",[store.id]);
  assert.deepEqual(await get('admin/pending',mod),{reports:0,appeals:0,menus:1,stores:0,revisits:0});
  for(const user of [a,b])assert.equal((await call('admin/pending','GET',undefined,user)).status,403);
  assert.equal((await call('admin/pending','GET',undefined,null)).status,401);
  await one('select food_diary.review_menu_candidate((select id from menu_candidates),true)');
  assert.equal((await get('visits/'+visit.id+'/reviews')).items[0].menuPending,false);
  assert.equal((await get('admin/pending',mod)).menus,0);
  assert.equal((await call('reviews/'+review.id,'PATCH',{visibility:'public'})).status,200);
  // A name that is already approved uses the catalog entry.
  const again=await (await call('reviews','POST',{...body,menuName:'된장찌개',foodUploadId:await upload(),tags:undefined})).json();
  assert.equal(await one('select custom_menu from reviews where id=$1',[again.id]),null);

  const comment=await call('reviews/'+review.id+'/comments','POST',{body:'저도 가볼게요'},b);
  assert.equal(comment.status,201);
  const card=async user=>(await get('feed',user)).items[0];
  assert.equal((await card(null)).commentCount,1);
  await db.query('insert into blocks(blocker,blocked) values($1,$2)',[a,b]);
  assert.equal((await card(mod)).commentCount,0);
  await db.exec('delete from blocks');

  // Sanctions name the content; staff only see content that is public.
  const report=async(type,id)=>(await (await call('reports','POST',{entityType:type,entityId:id,reason:'확인'},b)).json()).id;
  const first=await report('review',review.id);
  assert.equal((await get('admin/reports?status=pending',mod)).items[0].photoReviewId,review.id);
  const act=(id,data)=>call('admin/reports/'+id+'/actions','POST',data,mod);
  assert.equal((await act(first,{action:'warn',reason:'사진 확인',expectedVersion:1})).status,200);
  let notice=(await get('me/sanctions')).items[0];
  assert.deepEqual([notice.target.type,notice.target.storeName,notice.target.menuName],['review','새 식당','된장찌개']);
  assert.ok(notice.target.createdAt);
  assert.equal((await call('appeals','POST',{sanctionId:notice.id,reason:'다시 봐 주세요'})).status,202);
  assert.equal((await get('admin/pending',mod)).appeals,1);
  assert.equal((await get('admin/appeals',mod)).items[0].target.menuName,'된장찌개');
  assert.equal((await call('reviews/'+review.id,'PATCH',{visibility:'private'})).status,200);
  assert.equal((await get('admin/appeals',mod)).items[0].target,null);
  assert.equal((await get('me/sanctions')).items[0].target.menuName,'된장찌개');
  assert.equal((await get('admin/reports?status=closed',mod)).items[0].photoReviewId,null);

  // DEV-097 may purge the report; the member still sees the sanction.
  await db.exec('update sanctions set report_id=null');
  notice=(await get('me/sanctions')).items[0];
  assert.deepEqual([notice.target,notice.version],[null,1]);

  await db.exec('set role authenticated');
  await assert.rejects(one('select custom_menu from food_diary.reviews'),{code:'42501'});
  await db.exec('reset role');
});
