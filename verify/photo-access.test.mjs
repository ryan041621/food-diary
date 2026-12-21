import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {Miniflare} from 'miniflare';
import {pendingSql} from '../scripts/pending_sql.mjs';

test('direct review and photo URLs recheck current SQL policy even with files still present',async t=>{
  const db=new PGlite({extensions:{pgcrypto}});
  t.after(()=>db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  await db.exec(await readFile(new URL('../db/core.sql',import.meta.url),'utf8'));
  await db.exec(await pendingSql());
  const one=async(sql,args=[])=>Object.values((await db.query(sql,args)).rows[0])[0];
  const member=name=>one('insert into members(nickname,profile_completed) values($1,true) returning id',[name]);
  const author=await member('author'),viewer=await member('viewer');
  const store=await one("insert into stores(name,address,origin) values('Cafe','street','admin_observed') returning id");
  const menu=await one("insert into menus(store_id,name) values($1,'Tea') returning id",[store]);
  const visit=await one('insert into visits(member_id,store_id,recorded_date,activity_date,paid_krw) values($1,$2,current_date,current_date,987654) returning id',[author,store]);
  const asset=await one("insert into food_assets(member_id,storage_key,sha256) values($1,gen_random_uuid(),repeat('a',64)) returning id",[author]);
  const review=await one("insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,visibility) values($1,$2,$3,$4,$5,5,'public') returning id",[author,store,visit,menu,asset]);
  // Replace only the HTTP transport to PostgREST. Use the real SQL grants and feed.
  const worker=new Miniflare({
    compatibilityDate:'2026-07-30',r2Buckets:['FOOD_PHOTOS'],
    modules:await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','public-restaurants.mjs','photo-cleanup.mjs','visit-check.html'].map(async path=>({
      path,type:path.endsWith('.html')?'Text':'ESModule',contents:await readFile(new URL('../worker/'+path,import.meta.url),'utf8')
    }))),
    bindings:{SUPABASE_URL:'https://project.example',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test'},
    outboundService:async request=>{
      assert.equal(request.url,'https://project.example/rest/v1/rpc/food_diary_feed');
      const token=request.headers.get('authorization');
      const subject=token==='Bearer author'?author:token==='Bearer viewer'?viewer:'';
      const body=await request.json();
      return db.transaction(async tx=>{
        await tx.exec(subject?'set local role authenticated':'set local role anon');
        await tx.query("select set_config('test.subject',$1,true)",[subject]);
        const result=await tx.query('select public.food_diary_feed($1,$2,$3,$4) as feed',
          [body.review_input,body.region_input,body.cursor_input,body.query_input]);
        return Response.json(result.rows[0].feed);
      });
    }
  });
  t.after(()=>worker.dispose());
  const bucket=await worker.getR2Bucket('FOOD_PHOTOS');
  const key='food/'+author+'/'+asset+'.png';
  const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=','base64');
  await bucket.put(key,png);
  const region=crypto.randomUUID();
  await db.query('update stores set region_id=$1 where id=$2',[region,store]);
  const check=async(user,visible)=>{
    const get=path=>worker.dispatchFetch('https://app.example/v1/'+path,{headers:user?{Authorization:'Bearer '+user}:{}});
    const feed=await (await get('feed')).json();
    assert.equal(feed.items.length,visible?1:0);
    const filter=async (id,query)=>(await (await get('feed?regionId='+id+'&q='+query)).json()).items;
    assert.deepEqual(await filter(region,'Tea'),feed.items);
    assert.deepEqual(await filter(region,'Soup'),[]);
    assert.deepEqual(await filter(crypto.randomUUID(),'Tea'),[]);
    const detail=await get('reviews/'+review);
    const photo=await get('reviews/'+review+'/photo');
    for(const response of [photo,detail]){
      assert.equal(response.status,visible?200:404);
      assert.match(response.headers.get('cache-control'),/no-store/);
    }
    if(visible){
      const item=await detail.json();
      assert.deepEqual(feed.items[0],item);
      assert.equal(item.photoUrl,'https://app.example/v1/reviews/'+review+'/photo');
      assert.ok(!JSON.stringify(item).includes(asset) && !('paidKrw' in item));
      assert.deepEqual(Buffer.from(await photo.arrayBuffer()),png);
    }
  };
  await check('',true);
  await check('viewer',true);
  await db.query('insert into blocks(blocker,blocked) values($1,$2)',[author,viewer]);
  await check('viewer',false);
  await check('',true);
  await db.exec('delete from blocks');
  await check('viewer',true);
  for(const change of ["visibility='private'","visibility='public',hidden_at=now()","hidden_at=null,deleted_at=now()"]){
    await db.exec('update reviews set '+change);
    for(const user of ['','viewer','author'])await check(user,false);
  }
  assert.ok(await bucket.head(key));
});
