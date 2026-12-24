import {createHmac,createHash} from 'node:crypto';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { Miniflare } from 'miniflare';

test('Workers runtime forwards authenticated visit creation to the Supabase RPC', async t => {
  const source = name => readFile(new URL('../worker/' + name, import.meta.url), 'utf8');
  const storeId = '00000000-0000-4000-8000-000000000010';
  let upstream;
  const worker = new Miniflare({
    compatibilityDate: '2026-07-30',
    modules: [
      { type: 'ESModule', path: 'supabase.mjs', contents: await source('supabase.mjs') },
      { type: 'ESModule', path: 'naver.mjs', contents: await source('naver.mjs') },
      { type: 'ESModule', path: 'public-restaurants.mjs', contents: await source('public-restaurants.mjs') },
      { type: 'ESModule', path: 'photo-cleanup.mjs', contents: await source('photo-cleanup.mjs') },
      { type: 'ESModule', path: 'food-photos.mjs', contents: await source('food-photos.mjs') },
      { type: 'Text', path: 'visit-check.html', contents: await source('visit-check.html') },
    ],
    bindings: { OAUTH_PROVIDERS:'google, unknown,custom:naver,google', SUPABASE_URL: 'https://project.example', SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_test' },
    outboundService: async request => {
      upstream = {url: request.url, auth: request.headers.get('authorization'), data: await request.json()};
      if(request.url.endsWith('/rpc/food_diary_map_stores'))return Response.json({stores:[],truncated:false});
      if(request.url.endsWith('/rpc/food_diary_guest_search'))return upstream.data.query_input==='pending'
        ? new Response(null,{status:404}) : Response.json({stores:[]});
      if(request.url.endsWith('/rpc/food_diary_profile'))return Response.json({needsNickname:true});
      return Response.json({id: storeId});
    },
  });
  t.after(() => worker.dispose());
  const config=await worker.dispatchFetch('http://localhost/visit-check/config');
  assert.deepEqual((await config.json()).providers,['google','custom:naver']);
  assert.equal((await worker.dispatchFetch('http://localhost/v1/search/naver?q=cafe')).status,503);
  assert.equal(upstream,undefined);
  const directory='http://localhost/v1/search/map-stores';
  assert.equal((await worker.dispatchFetch(directory+'?lat=1')).status,400);
  assert.equal(upstream,undefined);
  assert.deepEqual(await worker.dispatchFetch(directory).then(r=>r.json()),{stores:[],truncated:false});
  assert.deepEqual(upstream.data,{});
  const mutate=(path,method,data,auth=true)=>worker.dispatchFetch('http://localhost/v1/'+path,{
    method,headers:auth?{authorization:'Bearer test'}:{},body:JSON.stringify(data)});
  const entry='visits/'+storeId;
  const patch={version:0,storeId,recordedDate:'2026-01-01',privateNote:'hello'};
  assert.equal((await mutate(entry,'PUT',patch,false)).status,401);
  assert.equal((await mutate(entry,'PUT',{...patch,privateNote:'x'.repeat(501)})).status,400);
  assert.equal((await mutate(entry,'PUT',patch)).status,200);
  assert.match(upstream.url,/food_diary_change_visit$/);
  assert.equal(upstream.data.note_input,'hello');
  assert.equal((await mutate(entry,'DELETE',{version:1})).status,200);
  assert.equal(upstream.data.remove_input,true);
  assert.equal((await mutate('me/favorites','PUT',{storeId,saved:true})).status,200);
  assert.deepEqual(upstream.data,{store_input:storeId,saved_input:true});
  const search=(q,authorization)=>worker.dispatchFetch('http://localhost/v1/search?q='+encodeURIComponent(q),
    {headers:authorization?{authorization}:{}});
  assert.equal((await search('  ')).status,400);
  assert.equal((await search('Cafe','invalid')).status,401);
  assert.equal((await search('pending').then(r=>r.json())).code,'GUEST_SEARCH_PENDING');
  assert.deepEqual(await search('서울 & Cafe').then(r=>r.json()),{stores:[]});
  assert.equal(upstream.auth,null);
  assert.equal(upstream.data.query_input,'서울 & Cafe');
  await search('','Bearer test');
  assert.match(upstream.url,/food_diary_search_stores$/);
  assert.equal(upstream.auth,'Bearer test');
  const response = await worker.dispatchFetch('http://localhost/v1/visits', {
    method: 'POST',
    headers: {Authorization: 'Bearer test', 'Idempotency-Key': 'test-create-visit-01'},
    body: JSON.stringify({storeId, recordedDate: '2026-12-11', paidKrw: 1000}),
  });
  assert.equal(response.status, 201);
  assert.equal(upstream.url, 'https://project.example/rest/v1/rpc/food_diary_create_visit');
  assert.equal(upstream.auth, 'Bearer test');
  assert.equal(upstream.data.store_id_input, storeId);
  const me = body => worker.dispatchFetch('http://localhost/v1/me',{
    method:body ? 'PUT':'GET',headers:{Authorization:'Bearer test'},body:JSON.stringify(body),
  });
  const firstLogin = await me();
  assert.equal(firstLogin.status,404);
  assert.equal((await firstLogin.json()).code,'PROFILE_REQUIRED');
  for (const invalid of [{nickname:' '},{nickname:'a',id:storeId},{nickname:'a',favoriteFood:42},{nickname:'a',regionId:'bad'}])
    assert.equal((await me(invalid)).status,400);
  assert.equal((await me({nickname:' Ryan ',favoriteFood:' Soup '})).status,200);
  assert.equal(upstream.url,'https://project.example/rest/v1/rpc/food_diary_put_profile');
  assert.deepEqual(upstream.data,{nickname_input:'Ryan',favorite_input:'Soup',region_input:null,region_id_input:null});
  const social = (path,method,body,auth=true) => worker.dispatchFetch('http://localhost/v1/'+path,{
    method,headers:{...(auth?{Authorization:'Bearer test'}:{}),'Idempotency-Key':storeId},body:JSON.stringify(body),
  });
  assert.equal((await social('me/withdrawal-challenge','POST',{},false)).status,401);
  assert.equal((await social('me/withdrawal-challenge','POST',{})).status,200);
  assert.deepEqual(upstream.data,{});
  const approval={challenge:storeId,confirm:true};
  for(const bad of [{confirm:false},{challenge:'bad'},{memberId:storeId}])
    assert.equal((await social('me/withdrawal','PUT',{...approval,...bad})).status,400);
  assert.equal((await social('me/withdrawal','PUT',approval)).status,202);
  assert.deepEqual(upstream.data,{challenge_input:storeId});
  for (const [path,kind] of [['members/'+storeId+'/follow','follow'],['reviews/'+storeId+'/like','like']]){
    for (const method of ['PUT','DELETE']){
      assert.equal((await social(path,method)).status,204);
      assert.deepEqual(upstream.data,{kind_input:kind,target_input:storeId,enabled_input:method==='PUT'});
    }
  }
  assert.equal((await social('visits/'+storeId+'/capture-token','POST',{})).status,201);
  assert.equal(upstream.url,'https://project.example/rest/v1/rpc/food_diary_capture');
  assert.equal((await social('visits/'+storeId+'/verification','PUT',{})).status,400);
  assert.equal((await social('stores/'+storeId,'GET',undefined,false)).status,200);
  assert.equal(upstream.url,'https://project.example/rest/v1/rpc/food_diary_store_detail');
  for(const prefix of ['','admin/']){
    assert.equal((await social(prefix+'store-submissions','GET')).status,200);
    assert.deepEqual(upstream.data,{admin_input:!!prefix});
  }
  assert.equal((await social('admin/store-submissions/'+storeId,'PUT',{reason:'checked',approve:true})).status,200);
  assert.deepEqual(upstream.data,{submission_input:storeId,reason_input:'checked',approve_input:true});
  const loc='admin/store-locations/'+storeId, queue='admin/revisits';
  for (const path of [loc,queue]){
    assert.equal((await social(path,'GET',undefined,false)).status,401);
    assert.equal((await social(path,'GET')).status,200);
    assert.deepEqual(upstream.data,path===loc?{store_input:storeId}:{});
  }
  const coords={province:'P',district:' D ',town:'T',version:0,latitude:37,longitude:127,reason:' checked '};
  for (const bad of [{version:-1},{latitude:91},{longitude:181},{town:' '},{reason:''}])
    assert.equal((await social(loc,'PUT',{...coords,...bad})).status,400);
  assert.equal((await social(loc,'PUT',coords)).status,200);
  assert.deepEqual(upstream.data,{store_input:storeId,province_input:'P',district_input:'D',town_input:'T',
    lat_input:37,lon_input:127,reason_input:'checked',version_input:0});
  const review=queue+'/'+storeId;
  assert.equal((await social(review,'PUT',{approve:'false',reason:'checked'})).status,400);
  assert.equal((await social(review,'PUT',{approve:false,reason:'checked'})).status,200);
  assert.deepEqual(upstream.data,{visit_input:storeId,approve_input:false,reason_input:'checked'});
  assert.equal((await social('admin/stores','GET',undefined,false)).status,401);
  assert.equal((await social('admin/stores?q=cafe','GET')).status,200);
  assert.deepEqual(upstream.data,{query_input:'cafe'});
  const changeStore=data=>social('admin/stores/'+storeId,'POST',{reason:'checked',...data});
  for (const bad of [{action:'merge',targetId:storeId},{action:'move'},{action:'close',address:'x'},{action:'close',reason:' '}])
    assert.equal((await changeStore(bad)).status,400);
  const targetId=crypto.randomUUID();
  assert.equal((await changeStore({action:'merge',targetId})).status,200);
  assert.deepEqual(upstream.data,{source_input:storeId,action_input:'merge',target_input:targetId,
    address_input:null,reason_input:'checked',key_input:storeId});
  const ranking = path=>social(path,'GET',undefined,false);
  for (const path of ['rankings','rankings?period=year','rankings?period=week&asOf=2026-02-29','ranking-regions?parentId=invalid'])
    assert.equal((await ranking(path)).status,400);
  assert.equal((await ranking('rankings?period=month&regionId='+storeId+'&asOf=2024-02-29')).status,200);
  assert.equal(upstream.url,'https://project.example/rest/v1/rpc/food_diary_rankings');
  assert.deepEqual(upstream.data,{period_input:'month',region_input:storeId,date_input:'2024-02-29'});
  assert.equal((await ranking('ranking-regions')).status,200);
  assert.deepEqual(upstream.data,{parent_input:null});
  const discussion='reviews/'+storeId+'/comments';
  assert.equal((await social(discussion,'GET',undefined,false)).status,200);
  assert.equal(upstream.auth,null);
  assert.equal((await social(discussion,'POST',{body:'hey'},false)).status,401);
  assert.equal((await social(discussion,'POST',{body:' '})).status,400);
  assert.equal((await social(discussion,'POST',{body:' hi '})).status,201);
  assert.equal(upstream.data.body_input,'hi');
  assert.equal(upstream.data.key_input,storeId);
  assert.equal((await social('reports','POST',{entityType:'review',entityId:storeId,reason:'spam'})).status,202);
  assert.equal(upstream.data.reason_input,'spam');
  assert.equal((await social('admin/reports','GET',undefined,false)).status,401);
  assert.equal((await social('admin/reports?status=closed&cursor=5','GET')).status,200);
  assert.equal(upstream.url,'https://project.example/rest/v1/rpc/food_diary_admin_reports');
  assert.deepEqual(upstream.data,{status_input:'closed',cursor_input:'5'});
  const adminPath='admin/reports/'+storeId+'/actions';
  const decision={action:'hide',expectedVersion:1,reason:'test'};
  for (const invalid of [{reason:' '},{expectedVersion:0},{actor:storeId}])
    assert.equal((await social(adminPath,'POST',{...decision,...invalid})).status,400);
  assert.equal((await social(adminPath,'POST',decision)).status,200);
  assert.deepEqual(upstream.data,{report_input:storeId,action_input:'hide',reason_input:'test',version_input:1,key_input:storeId});
  for(const action of ['hold_xp','release_xp']){
    assert.equal((await social(adminPath,'POST',{...decision,action})).status,200);
    assert.equal(upstream.url,'https://project.example/rest/v1/rpc/food_diary_hold_xp');
    assert.equal(upstream.data.action_input,action);
  }
  for(const days of [0,null,366,1.2])assert.equal((await social(adminPath,'POST',{...decision,action:'restrict',days})).status,400);
  assert.equal((await social(adminPath,'POST',{...decision,action:'restrict',days:2})).status,200);
  assert.equal(upstream.data.days_input,2);
  assert.equal((await social('me/sanctions','GET')).status,200);
  assert.equal(upstream.data.admin_input,false);
  assert.equal((await social('admin/appeals','GET')).status,200);
  assert.equal(upstream.data.admin_input,true);
  assert.equal((await social('appeals','POST',{sanctionId:storeId,reason:'appeal'})).status,202);
  assert.equal(upstream.data.sanction_input,storeId);
  assert.equal((await social('admin/appeals/'+storeId+'/actions','POST',{...decision,action:'accept'})).status,200);
  assert.equal(upstream.data.appeal_input,storeId);

  const progress = await worker.dispatchFetch('http://localhost/v1/me/progress',{headers:{Authorization:'Bearer test'}});
  assert.equal(progress.status,200);
  assert.equal(upstream.url,'https://project.example/rest/v1/rpc/food_diary_progress');
  assert.deepEqual(upstream.data,{});
  const calendar = month => worker.dispatchFetch('http://localhost/v1/visits?month=' + month, {
    headers:{Authorization:'Bearer test'},
  });
  assert.equal((await calendar('2024-13')).status,400);
  assert.equal((await calendar('2024-02')).status,200);
  assert.equal(upstream.url,'https://project.example/rest/v1/rpc/food_diary_calendar');
  assert.deepEqual(upstream.data,{month_input:'2024-02'});
  const candidateId = crypto.randomUUID();
  const vote = agrees => worker.dispatchFetch(`http://localhost/v1/stores/${storeId}/menus/votes`, {
    method: 'POST',
    headers: {Authorization:'Bearer test'},
    body: JSON.stringify({candidateId, agrees}),
  });
  assert.equal((await vote('false')).status, 400);
  assert.equal((await vote(false)).status, 200);
  assert.equal(upstream.url, 'https://project.example/rest/v1/rpc/food_diary_vote_menu');
  assert.deepEqual(upstream.data, {store_input:storeId, candidate_input:candidateId, agrees_input:false});
});

import { crc32, deflateSync } from 'node:zlib';

function png(pixel, metadata = false,width=1,height=1,color=6) {
  function block(type, data) {
    const out = Buffer.alloc(12 + data.length);
    out.writeUInt32BE(data.length);
    out.write(type, 4);
    out.set(data, 8);
    out.writeUInt32BE(crc32(out.subarray(4,-4)), out.length-4);
    return out;
  }
  const header=Buffer.from('00000001000000010806000000','hex');
  header[9]=color;
  header.writeUInt32BE(width,0);
  header.writeUInt32BE(height,4);
  return Buffer.concat([
    Buffer.from('89504e470d0a1a0a','hex'),
    block('IHDR', header),
    ...(metadata ? [block('eXIf',Buffer.from('private-location'))] : []),
    block('IDAT',deflateSync(Buffer.from(pixel))),
    block('IEND',Buffer.alloc(0)),
  ]);
}

test('private R2 food photos validate, strip metadata and prevent replacement and cross-account reads', async t => {
  const source = name => readFile(new URL('../worker/' + name, import.meta.url), 'utf8');
  const users = {a:crypto.randomUUID(), b:crypto.randomUUID(),closed:crypto.randomUUID()};
  const secret = 'a'.repeat(64);
  let submitted, deleted = false, receiptPatch,ack;
  const worker = new Miniflare({
    compatibilityDate:'2026-07-30',
    modules:await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','public-restaurants.mjs','photo-cleanup.mjs','visit-check.html'].map(async path =>
      ({path, type:path.endsWith('.html') ? 'Text':'ESModule', contents:await source(path)}))),
    bindings:{PHOTO_SIGNING_KEY:secret,SUPABASE_URL:'https://project.example',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test'},
    r2Buckets:['FOOD_PHOTOS'],
    outboundService:async request=>{
      if(request.url.endsWith('/rpc/food_diary_receipt_owner'))
        return Response.json(request.headers.get('authorization')==='Bearer a'?users.a:null);
      if(request.url.endsWith('/rpc/food_diary_edit_expense')) {
        const prior=receiptPatch?.patch_input.receiptUploadId;
        receiptPatch=await request.json();
        return Response.json({visit:{id:receiptPatch.visit_input},retired:prior?['receipt/'+users.a+'/'+prior+'.png']:[]});
      }
      if(request.url.endsWith('/rpc/food_diary_ack_receipts')){
        ack=await request.json();
        return new Response(null,{status:204});
      }
      if(request.url.endsWith('/rpc/food_diary_submit_store')) return Response.json(await request.json());
      if(request.url.endsWith('/rpc/food_diary_evidence_owner')) return Response.json(request.headers.get('authorization')==='Bearer a'?users.a:null);
      if(request.url.endsWith('/rpc/food_diary_submit_board')) return Response.json(await request.json());
      if(request.url.endsWith('/rpc/food_diary_board_owner')) return Response.json(request.headers.get('authorization')==='Bearer a'?users.a:null);
      if(request.url.endsWith('/rpc/food_diary_verify')) return Response.json(await request.json());
      if(request.url.endsWith('/rpc/food_diary_feed')) {
        const token = request.headers.get('authorization');
        if(token==='Bearer invalid')return new Response(null,{status:401});
        const items = deleted || token==='Bearer b' ? [] : [{
          id:submitted.visit_input,memberId:users.a,foodUploadId:submitted.photo_input,
          visibility:token==='Bearer unexpected'?'private':'public',tags:['친절해요'],paidKrw:300,privateNote:'private',receiptUploadId:submitted.photo_input,latitude:37,
        }];
        return Response.json({items,nextCursor:null});
      }
      if(request.url.endsWith('/rpc/food_diary_photo_owner')) {
        const {photo_input} = await request.json();
        const allowed = !deleted && submitted?.photo_input === photo_input && request.headers.get('authorization') === 'Bearer a';
        return Response.json(allowed ? users.a : null);
      }
      if(request.url.endsWith('/rpc/food_diary_save_review')) {submitted = await request.json(); return Response.json({xpGranted:40});}
      if(request.url.endsWith('/rpc/food_diary_upload_actor')){
        const actor=request.headers.get('authorization').split(' ')[1];
        return actor==='closed'?new Response(null,{status:401}):Response.json({id:users[actor]});
      }
      assert.equal(request.url,'https://project.example/auth/v1/user');
      const id = users[request.headers.get('authorization').split(' ')[1]];
      return id ? Response.json({id}) : new Response(null,{status:401});
    },
  });
  t.after(()=>worker.dispose());
  const id = crypto.randomUUID();
  const send = (user, body) => worker.dispatchFetch('http://localhost/v1/food-photos/'+id,{
    method:body?'PUT':'GET',body,headers:{authorization:'Bearer '+user,'content-type':'image/png'},
  });
  const original = png([0,1,2,3,255],true);
  assert.equal((await send('invalid',original)).status,401);
  for (const bad of [original.subarray(0,30), png([5,1,2,3,255]), png([0,1]), png(new Uint8Array(50000))]) {
    assert.equal((await send('a',bad)).status,400);
  }
  const receipt=(user,body)=>worker.dispatchFetch('http://localhost/v1/receipts/'+id,{
    method:body?'PUT':'GET',headers:{authorization:'Bearer '+user,'content-type':'image/png'},body});
  const edit=(data,version='"0"',user='a')=>worker.dispatchFetch('http://localhost/v1/visits/'+id,{
    method:'PATCH',headers:{authorization:'Bearer '+user,'If-Match':version},body:JSON.stringify(data)});
  assert.equal((await edit({paidKrw:0},'bad')).status,400);
  for (const bad of [{paidKrw:-1},{paidKrw:'10'},{receiptUploadId:[id]},{userId:id},{}])
    assert.equal((await edit(bad)).status,400);
  assert.equal((await receipt('a',original)).status,201);
  assert.equal((await receipt('b')).status,404);
  assert.equal((await edit({receiptUploadId:id},'"0"','b')).status,422);
  assert.equal((await edit({receiptUploadId:id,paidKrw:0})).status,200);
  assert.equal(receiptPatch.proof_input,createHmac('sha256',secret).update(['receipt',users.a,id,receiptPatch.hash_input].join(':')).digest('hex'));
  const personal=await receipt('a');
  assert.equal(personal.headers.get('cache-control'),'private, no-store');
  assert.ok(!Buffer.from(await personal.arrayBuffer()).includes('private-location'));
  const removed=await edit({receiptUploadId:null},'"1"');
  assert.deepEqual(await removed.json(),{id});
  assert.equal(receiptPatch.version_input,1);
  assert.deepEqual(ack,{ids_input:[id]});
  assert.equal((await receipt('a')).status,404);
  const storeEvidence=(user,body)=>worker.dispatchFetch('http://localhost/v1/store-evidence/'+id,{
    method:body?'PUT':'GET',headers:{authorization:'Bearer '+user,'content-type':'image/png'},body});
  const submitStore=(user,lat,correctionOf)=>worker.dispatchFetch('http://localhost/v1/store-submissions',{
    method:'POST',headers:{authorization:'Bearer '+user,'Idempotency-Key':id},
    body:JSON.stringify({name:'Cafe',address:'Road',lat,lng:127,evidenceUploadId:id,correctionOf})});
  assert.equal((await storeEvidence('a',original)).status,201);
  assert.equal((await storeEvidence('b')).status,404);
  assert.equal((await storeEvidence('a')).status,200);
  assert.equal((await submitStore('b',37)).status,422);
  assert.equal((await submitStore('a',91)).status,400);
  assert.equal((await submitStore('a',37,{id,name:'Cafe',address:'Road'})).status,400);
  const correction=await (await submitStore('a',37,{id,name:'Old',address:'Road'})).json();
  assert.equal(correction.correction_input,id);
  assert.equal(correction.old_name,'Old');
  const storeResponse=await submitStore('a',37);
  assert.equal(storeResponse.status,202);
  const signed=await storeResponse.json();
  assert.equal(signed.proof_input,createHmac('sha256',secret).update(['store',users.a,id,signed.hash_input].join(':')).digest('hex'));
  const board=(user,body)=>worker.dispatchFetch('http://localhost/v1/menu-boards/'+id,{
    method:body?'PUT':'GET',headers:{authorization:'Bearer '+user,'content-type':'image/png'},body});
  const propose=(user,ids)=>worker.dispatchFetch('http://localhost/v1/menu-submissions',{
    method:'POST',headers:{authorization:'Bearer '+user,'Idempotency-Key':id},
    body:JSON.stringify({storeId:id,candidate:{name:'Rice',priceKrw:4500},menuBoardUploadIds:ids})});
  assert.equal((await board('a',original)).status,201);
  assert.equal((await board('b')).status,404);
  assert.equal((await board('a')).status,200);
  assert.equal((await propose('a',[id,id])).status,400);
  assert.equal((await propose('b',[id])).status,422);
  const proposal=await propose('a',[id]);
  assert.equal(proposal.status,202);
  const [proof]=(await proposal.json()).boards_input;
  assert.equal(proof.proof_input,createHmac('sha256',secret).update(['menu',users.a,id,proof.hash_input].join(':')).digest('hex'));
  assert.equal((await send('closed',original)).status,401);
  const saved = await send('a',original);
  assert.equal(saved.status,201,await saved.text());
  assert.equal((await send('a',png([0,1,2,3,255]))).status,200);
  assert.equal((await send('a',png([0,9,2,3,255]))).status,409);
  assert.equal((await send('b')).status,404);
  assert.equal((await send('a')).status,404);
  const submit = (user,data={}) => worker.dispatchFetch('http://localhost/v1/reviews',{
    method:'POST',headers:{authorization:'Bearer '+user,'Idempotency-Key':id},
    body:JSON.stringify({visitId:crypto.randomUUID(),menuId:crypto.randomUUID(),foodUploadId:id,stars:5,visibility:'private',...data}),
  });
  for (const bad of [{stars:1.5},{foodUploadId:[id]},{foodUploadId:null},{hash_input:'fake'}])
    assert.equal((await submit('a',bad)).status,400);
  assert.equal((await submit('b')).status,422);
  assert.equal(submitted,undefined);
  assert.equal((await submit('a')).status,201);
  const verify = user=>worker.dispatchFetch('http://localhost/v1/visits/'+submitted.visit_input+'/verification',{
    method:'PUT',headers:{authorization:'Bearer '+user,'Idempotency-Key':id},
    body:JSON.stringify({uploadId:id,captureToken:id,latitude:37,longitude:127,accuracyM:4}),
  });
  assert.equal((await verify('b')).status,422);
  const evidence=await (await verify('a')).json();
  assert.ok(Number.isSafeInteger(evidence.uploaded_input));
  assert.match(evidence.signature_input,/^[0-9a-f]{64}$/);
  const photo = await send('a');
  assert.equal(photo.headers.get('cache-control'),'private, no-store');
  const clean = Buffer.from(await photo.arrayBuffer());
  assert.ok(!clean.includes('private-location'));
  assert.deepEqual(clean.subarray(0,33),original.subarray(0,33));
  assert.equal((await send('b')).status,404);
  const publicGet = (suffix,user) => worker.dispatchFetch('http://localhost/v1/'+suffix,{
    headers:user ? {authorization:'Bearer '+user} : {},
  });
  const reviewId = submitted.visit_input;
  const feed = await publicGet('feed');
  const review = (await feed.json()).items[0];
  assert.equal(review.photoUrl,'http://localhost/v1/reviews/'+reviewId+'/photo');
  for (const result of [review,await (await publicGet('reviews/'+reviewId)).json()]) {
    assert.deepEqual(result.tags,['친절해요']);
    for(const hidden of ['foodUploadId','paidKrw','privateNote','receiptUploadId','latitude'])
      assert.ok(!(hidden in result),hidden);
  }
  assert.equal((await publicGet('reviews/'+reviewId)).status,200);
  const publicPng = await publicGet('reviews/'+reviewId+'/photo');
  assert.equal(publicPng.headers.get('cache-control'),'private, no-store');
  assert.deepEqual(Buffer.from(await publicPng.arrayBuffer()),clean);
  assert.equal((await publicGet('reviews/'+reviewId+'/photo','b')).status,404);
  assert.equal((await publicGet('reviews/'+reviewId,'b')).status,404);
  assert.deepEqual((await (await publicGet('feed','unexpected')).json()).items,[]);
  assert.equal((await publicGet('reviews/'+reviewId,'unexpected')).status,404);
  assert.equal((await publicGet('reviews/'+reviewId+'/photo','unexpected')).status,404);
  assert.equal((await publicGet('feed','invalid')).status,401);
  assert.equal((await publicGet('me/blocks')).status,401);
  deleted = true;
  assert.equal((await publicGet('reviews/'+reviewId+'/photo')).status,404);
  assert.equal((await send('a')).status,404);
  const hash = createHash('sha256').update(clean).digest('hex');
  assert.equal(submitted.hash_input,hash);
  assert.equal(submitted.proof_input,createHmac('sha256',secret).update([users.a,id,hash].join(':')).digest('hex'));

  const patternId=crypto.randomUUID();
  const picture=png(checkerRows(1),false,36,32);
  const put=await worker.dispatchFetch('http://localhost/v1/food-photos/'+patternId,{
    method:'PUT',headers:{authorization:'Bearer a','content-type':'image/png'},body:picture});
  assert.equal(put.status,201);
  assert.equal((await submit('a',{foodUploadId:patternId})).status,201);
  const bits='1010101001010101'.repeat(4);
  const signature=createHmac('sha256',secret).update([users.a,patternId,submitted.hash_input,bits].join(':')).digest('hex');
  assert.equal(submitted.proof_input,bits+':'+signature);
});

import {sanitizePhoto} from '../worker/food-photos.mjs';

function checkerRows(filter,shift=0){
  const raw=[];
  for(let y=0;y<32;y++){
    raw.push(filter);
    let prior=0;
    for(let x=0;x<36;x++){
      const value=(((x>>2)+(y>>2))%2?220:20)+shift;
      const channel=filter?value-prior:value;
      raw.push(channel,channel,channel,filter&&x?0:255);
      prior=value;
    }
  }
  return Uint8Array.from(raw);
}

test('normalized food photos distinguish exact duplicates from advisory visual matches',async()=>{
  async function compute(rows,color=6){
    const info={};
    const file=await sanitizePhoto(new Blob([png(rows,false,36,32,color)]).stream(),info);
    return {pattern:info.pattern,hash:createHash('sha256').update(Buffer.from(file)).digest('hex')};
  }
  const base=await compute(checkerRows(0));
  assert.equal(base.pattern,'1010101001010101'.repeat(4));
  assert.deepEqual(await compute(checkerRows(1)),base);
  const rgba=checkerRows(0);
  const rgb=rgba.filter((_,i)=>i%145===0 || i%145%4!==0);
  assert.deepEqual(await compute(rgb,2),base);
  for(const filter of [2,3,4]){
    const encoded=rgba.slice();
    for(let i=0;i<rgba.length;i++){
      if(i%145===0){encoded[i]=filter;continue;}
      const left=i%145>4?rgba[i-4]:0,up=i>=145?rgba[i-145]:0;
      const diag=i%145>4&&i>=145?rgba[i-149]:0;
      const p=left+up-diag;
      const nearest=[left,up,diag].sort((a,b)=>Math.abs(a-p)-Math.abs(b-p))[0];
      encoded[i]-=filter===2?up:filter===3?Math.floor((left+up)/2):nearest;
    }
    assert.deepEqual(await compute(encoded),base);
  }
  const brighter=await compute(checkerRows(1,10));
  assert.equal(brighter.pattern,base.pattern);
  assert.notEqual(brighter.hash,base.hash);
  assert.equal((await compute(checkerRows(0).with(4,0))).pattern,undefined);
  const uniform=checkerRows(0);
  for(let i=0;i<uniform.length;i++) if(i%145%4) uniform[i]=10;
  assert.equal((await compute(uniform)).pattern,undefined);
});

test('Naver search reserves before calling, isolates credentials and preserves provider order', async t=>{
  const calls=[];
  let budget='disabled',status=200;
  const item={title:'<b>식당</b>',link:'https://example.com',category:'음식점',address:'서울',mapx:'1',mapy:'2'};
  const items=[item,{...item,title:'두 번째'}];
  const worker=new Miniflare({
    compatibilityDate:'2026-07-30',
    modules:await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','public-restaurants.mjs','photo-cleanup.mjs','visit-check.html'].map(async path=>({
      type:path.endsWith('.html')?'Text':'ESModule',path,contents:await readFile(new URL('../worker/'+path,import.meta.url),'utf8')
    }))),
    bindings:{SUPABASE_URL:'https://project.example',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test',
      NAVER_SEARCH_ENABLED:'true',NAVER_CLIENT_ID:'test-id',NAVER_CLIENT_SECRET:'test-secret',NAVER_BUDGET_KEY:'a'.repeat(64)},
    outboundService:async request=>{
      calls.push({url:new URL(request.url),headers:request.headers,body:await request.text()});
      return request.url.startsWith('https://project.example/') ? Response.json(budget) : Response.json({items},{status});
    }
  });
  t.after(()=>worker.dispose());
  const run=(q='서울 & 카페')=>worker.dispatchFetch('http://localhost/v1/search/naver?q='+encodeURIComponent(q),
    {headers:{Authorization:'Bearer user'}});
  const config=await (await worker.dispatchFetch('http://localhost/visit-check/config')).json();
  assert.equal(config.naverEnabled,true);
  assert.ok(!JSON.stringify(config).includes('test-secret'));
  assert.equal((await run(' ')).status,400);
  assert.equal(calls.length,0);
  assert.equal((await run()).status,503);
  budget='limited';
  assert.equal((await run()).status,429);
  assert.equal(calls.length,2);
  budget='reserved';
  const response=await run();
  assert.equal(response.status,200);
  assert.match(response.headers.get('cache-control'),/no-store/);
  assert.deepEqual(await response.json(),{source:'naver_search',items});
  assert.equal(calls.length,4);
  assert.equal(calls[2].url.pathname,'/rest/v1/rpc/food_diary_reserve_naver');
  assert.deepEqual(JSON.parse(calls[2].body),{proof:'a'.repeat(64)});
  assert.equal(calls[3].url.origin,'https://naverapihub.apigw.ntruss.com');
  assert.equal(calls[3].url.pathname,'/search/v1/local');
  assert.equal(calls[3].url.searchParams.get('display'),'5');
  assert.equal(calls[3].headers.get('x-ncp-apigw-api-key-id'),'test-id');
  assert.equal(calls[2].headers.has('x-ncp-apigw-api-key'),false);
  assert.equal(calls[2].headers.has('x-ncp-apigw-api-key-id'),false);
  assert.equal(calls[3].headers.has('x-naver-client-secret'),false);
  assert.equal(calls[3].url.searchParams.get('query'),'서울 & 카페');
  assert.equal(calls[3].headers.get('x-ncp-apigw-api-key'),'test-secret');
  assert.equal(calls[3].headers.get('apikey'),null);
  assert.ok(calls.every(c=>!c.headers.has('authorization')));
  status=429;
  assert.equal((await run()).status,429);
  status=500;
  assert.equal((await run()).status,503);
});

test('public restaurant search checks the session, filters open businesses and converts EPSG:5174', async t=>{
  const calls=[];
  let user=200,rows=[
    {BPLC_NM:'한옥집 숯불갈비',ROAD_NM_ADDR:'서울특별시 금천구 시흥대로141길 71, 지상1층 (독산동)',LOTNO_ADDR:'서울특별시 금천구 독산동 1',
      SNTTN_BZSTAT_NM:'한식',LCPMT_YMD:'2024-01-02',CRD_INFO_X:'190878.96',CRD_INFO_Y:'441548.87'},
    {BPLC_NM:'좌표 없음',ROAD_NM_ADDR:'',LOTNO_ADDR:'서울특별시 마포구 서교동 1',SNTTN_BZSTAT_NM:'',LCPMT_YMD:'',CRD_INFO_X:'',CRD_INFO_Y:''},
    {BPLC_NM:'',ROAD_NM_ADDR:'서울',LOTNO_ADDR:'',CRD_INFO_X:'1',CRD_INFO_Y:'1'},
  ];
  const worker=new Miniflare({
    compatibilityDate:'2026-07-30',
    modules:await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','public-restaurants.mjs','photo-cleanup.mjs','visit-check.html'].map(async path=>({
      type:path.endsWith('.html')?'Text':'ESModule',path,contents:await readFile(new URL('../worker/'+path,import.meta.url),'utf8')
    }))),
    bindings:{SUPABASE_URL:'https://project.example',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test',DATA_GO_KR_KEY:'k'.repeat(64)},
    outboundService:async request=>{
      calls.push({url:new URL(request.url),headers:request.headers});
      if(request.url.startsWith('https://project.example/')) return Response.json({id:'u'},{status:user});
      const item=typeof rows==='function'?rows(new URL(request.url)):rows;
      return Response.json({response:{body:{totalCount:Array.isArray(item)?item.length:1,items:{item}}}});
    }
  });
  t.after(()=>worker.dispose());
  const run=(query,headers={Authorization:'Bearer user'})=>worker.dispatchFetch('http://localhost/v1/search/public-restaurants?'+query,{headers});
  const config=await (await worker.dispatchFetch('http://localhost/visit-check/config')).json();
  assert.equal(config.publicRestaurantsEnabled,true);
  assert.ok(!JSON.stringify(config).includes('kkkk'));
  for(const q of ['q=a','q=','q=a%25b','q=%ED%95%9C%EC%98%A5&q=x','q=%ED%95%9C%EC%98%A5&area='+'a'.repeat(41)])
    assert.equal((await run(q)).status,400,q);
  assert.equal((await run('q=%ED%95%9C%EC%98%A5',{})).status,401);
  assert.equal(calls.length,0);
  user=401;
  assert.equal((await run('q=%ED%95%9C%EC%98%A5')).status,401);
  assert.equal(calls.length,1);
  user=200;
  const response=await run('q='+encodeURIComponent('한옥집')+'&area='+encodeURIComponent('금천구'));
  assert.equal(response.status,200);
  assert.match(response.headers.get('cache-control'),/no-store/);
  const body=await response.json();
  assert.equal(body.source,'mois_general_restaurants');
  assert.equal(body.items.length,2);
  const [first,second]=body.items;
  assert.equal(first.name,'한옥집 숯불갈비');
  assert.equal(first.permitDate,'2024-01-02');
  assert.ok(Math.abs(first.lat-37.476078)<0.00001 && Math.abs(first.lng-126.897673)<0.00001, JSON.stringify(first));
  assert.deepEqual([second.lat,second.lng,second.permitDate,second.roadAddress],[null,null,null,'']);
  const auth=calls[1], api=calls[2];
  assert.equal(auth.url.pathname,'/auth/v1/user');
  assert.equal(auth.headers.get('authorization'),'Bearer user');
  assert.equal(api.url.origin+api.url.pathname,'https://apis.data.go.kr/1741000/general_restaurants/info');
  assert.equal(api.url.searchParams.get('serviceKey'),'k'.repeat(64));
  assert.equal(api.url.searchParams.get('cond[BPLC_NM::LIKE]'),'한옥집');
  assert.equal(api.url.searchParams.get('cond[ROAD_NM_ADDR::LIKE]'),'금천구');
  assert.equal(api.url.searchParams.get('cond[SALS_STTS_CD::EQ]'),'01');
  assert.equal(api.headers.has('authorization'),false);
  rows='bad';
  assert.equal((await run('q=%ED%95%9C%EC%98%A5')).status,503);
  // 띄어쓰기가 다른 상호: 정확히 못 찾으면 글자 사이를 비워 한 번 더 찾고, 띄어쓰기를 뺀 상호로 거른다.
  calls.length=0;
  const spaced={BPLC_NM:'어쩌다 마주친 한식당',ROAD_NM_ADDR:'서울특별시 금천구 가산디지털1로 30, 1층 101호 (가산동)',LOTNO_ADDR:'',
    SNTTN_BZSTAT_NM:'한식',LCPMT_YMD:'',CRD_INFO_X:'',CRD_INFO_Y:''};
  rows=request=>request.searchParams.get('cond[BPLC_NM::LIKE]').includes('%')
    ? [spaced,{...spaced,BPLC_NM:'어쩌다 마주 친구 한잔'}] : [];
  const loose=await (await run('q='+encodeURIComponent('어쩌다마주친한'))).json();
  assert.deepEqual(loose.items.map(i=>i.name),['어쩌다 마주친 한식당']);
  assert.equal(loose.total,1);
  const lookups=calls.filter(c=>c.url.hostname==='apis.data.go.kr');
  assert.deepEqual(lookups.map(c=>c.url.searchParams.get('cond[BPLC_NM::LIKE]')),['어쩌다마주친한','어%쩌%다%마%주%친%한']);
  assert.equal(lookups[1].url.searchParams.get('numOfRows'),'30');
  // 한 건을 객체로 주는 응답도 받는다
  rows=()=>spaced;
  assert.equal((await (await run('q='+encodeURIComponent('어쩌다'))).json()).items.length,1);
  // 끊긴 연결은 한 번 더 시도한다
  let drops=1;
  rows=()=>{ if(drops-->0) throw new Error('reset'); return [spaced]; };
  assert.equal((await (await run('q='+encodeURIComponent('어쩌다'))).json()).items.length,1);
  // UI-073: 약 1km 단위로 뭉갠 위치만 받아 근처(약 5km) → 넓게(약 20km) → 전국 순으로 찾는다.
  for(const q of ['lat=37.481&lng=126.88','lat=37.48','lat=40.00&lng=126.88','lat=37.48&lng=126.88&lat=37.49','lat=3e1&lng=126.88'])
    assert.equal((await run('q='+encodeURIComponent('김밥')+'&'+q)).status,400,q);
  calls.length=0;
  const kimbap={...spaced,BPLC_NM:'김밥천국',CRD_INFO_X:'190878.96',CRD_INFO_Y:'441548.87'};
  rows=request=>request.searchParams.get('cond[CRD_INFO_X::GTE]') && Number(request.searchParams.get('cond[CRD_INFO_X::LTE]'))
    - Number(request.searchParams.get('cond[CRD_INFO_X::GTE]')) > 10000 ? [kimbap] : [];
  const near=await (await run('q='+encodeURIComponent('김밥천국')+'&lat=37.48&lng=126.88')).json();
  assert.equal(near.scope,'wide');
  assert.deepEqual(near.items.map(i=>i.name),['김밥천국']);
  const boxes=calls.filter(c=>c.url.hostname==='apis.data.go.kr').map(c=>c.url.searchParams);
  assert.deepEqual(boxes.map(b=>Number(b.get('cond[CRD_INFO_X::LTE]'))-Number(b.get('cond[CRD_INFO_X::GTE]'))),[5000,20000]);
  assert.deepEqual(boxes.map(b=>b.get('numOfRows')),['100','100']);
  // 박스 가운데가 보낸 위치(EPSG:5174)와 맞는지
  const cx=(Number(boxes[0].get('cond[CRD_INFO_X::LTE]'))+Number(boxes[0].get('cond[CRD_INFO_X::GTE]')))/2;
  const cy=(Number(boxes[0].get('cond[CRD_INFO_Y::LTE]'))+Number(boxes[0].get('cond[CRD_INFO_Y::GTE]')))/2;
  const {tm5174ToWgs84}=await import('../worker/public-restaurants.mjs');
  const back=tm5174ToWgs84(cx,cy);
  assert.ok(Math.abs(back.lat-37.48)<0.0001 && Math.abs(back.lng-126.88)<0.0001, JSON.stringify(back));
  // 근처에 하나도 없으면 전국 10건(scope=nationwide)
  calls.length=0;
  rows=request=>request.searchParams.get('cond[CRD_INFO_X::GTE]') ? [] : [kimbap];
  const nationwide=await (await run('q='+encodeURIComponent('김밥천국')+'&lat=37.48&lng=126.88')).json();
  assert.equal(nationwide.scope,'nationwide');
  assert.equal(calls.filter(c=>c.url.hostname==='apis.data.go.kr').length,3);
  // 위치 없이 찾으면 scope를 붙이지 않는다
  assert.equal((await (await run('q='+encodeURIComponent('김밥천국'))).json()).scope,undefined);
});

test('public restaurant search is unavailable without a key', async t=>{
  const worker=new Miniflare({
    compatibilityDate:'2026-07-30',
    modules:await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','public-restaurants.mjs','photo-cleanup.mjs','visit-check.html'].map(async path=>({
      type:path.endsWith('.html')?'Text':'ESModule',path,contents:await readFile(new URL('../worker/'+path,import.meta.url),'utf8')
    }))),
    bindings:{SUPABASE_URL:'https://project.example',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test'},
    outboundService:()=>{throw Error('no outbound');}
  });
  t.after(()=>worker.dispose());
  const response=await worker.dispatchFetch('http://localhost/v1/search/public-restaurants?q=%ED%95%9C%EC%98%A5',{headers:{Authorization:'Bearer user'}});
  assert.equal(response.status,503);
  assert.equal((await response.json()).code,'PROVIDER_UNAVAILABLE');
});

test('direct registration sends a map-confirmed point as a candidate and falls back before the SQL', async t=>{
  const calls=[];
  let missing=false;
  const worker=new Miniflare({
    compatibilityDate:'2026-07-30',
    modules:await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','public-restaurants.mjs','photo-cleanup.mjs','visit-check.html'].map(async path=>({
      type:path.endsWith('.html')?'Text':'ESModule',path,contents:await readFile(new URL('../worker/'+path,import.meta.url),'utf8')
    }))),
    bindings:{SUPABASE_URL:'https://project.example',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test'},
    outboundService:async request=>{
      const url=new URL(request.url);
      calls.push({path:url.pathname,body:await request.json()});
      if(missing && url.pathname.endsWith('_at')) return Response.json({code:'PGRST202'},{status:404});
      return Response.json({id:'s',name:'A',address:'B',...(url.pathname.endsWith('_at')?{locationCandidate:true}:{})});
    }
  });
  t.after(()=>worker.dispose());
  const post=body=>worker.dispatchFetch('http://localhost/v1/stores',{method:'POST',
    headers:{Authorization:'Bearer user','content-type':'application/json','idempotency-key':crypto.randomUUID()},body:JSON.stringify(body)});
  for(const bad of [{lat:37.4},{lat:37.4,lng:126.9},{lat:'37',lng:126.9,fromPublic:true},{lat:40,lng:126.9,fromPublic:false},
    {lat:37.4,lng:133,fromPublic:true},{lat:37.4,lng:126.9,fromPublic:'yes'},{wrongLocation:true},
    {lat:37.4,lng:126.9,fromPublic:false,wrongLocation:true},{lat:37.4,lng:126.9,fromPublic:true,wrongLocation:1}])
    assert.equal((await post({name:'A',address:'B',...bad})).status,400,JSON.stringify(bad));
  assert.equal(calls.length,0);
  assert.equal((await (await post({name:'A',address:'B'})).json()).locationCandidate,undefined);
  assert.deepEqual(calls.pop(),{path:'/rest/v1/rpc/food_diary_register_store',body:{name_input:'A',address_input:'B'}});
  const saved=await post({name:'A',address:'B',lat:37.476078,lng:126.897673,fromPublic:true});
  assert.equal(saved.status,200);
  assert.equal((await saved.json()).locationCandidate,true);
  assert.deepEqual(calls.pop(),{path:'/rest/v1/rpc/food_diary_register_store_at',
    body:{name_input:'A',address_input:'B',lat_input:37.476078,lng_input:126.897673,public_input:true}});
  assert.equal((await post({name:'A',address:'B',lat:37.476078,lng:126.897673,fromPublic:true,wrongLocation:true})).status,200);
  assert.deepEqual(calls.pop().body,{name_input:'A',address_input:'B',lat_input:37.476078,lng_input:126.897673,public_input:true,wrong_input:true});
  missing=true;
  // SQL 적용 전: 알림 없이 후보, 그것도 없으면 이름·주소만 등록
  assert.equal((await post({name:'A',address:'B',lat:37.476078,lng:126.897673,fromPublic:true,wrongLocation:true})).status,200);
  assert.deepEqual(calls.splice(-3).map(c=>Object.keys(c.body).length),[6,5,2]);
  const fallback=await post({name:'A',address:'B',lat:37.476078,lng:126.897673,fromPublic:false});
  assert.equal(fallback.status,200);
  assert.equal((await fallback.json()).locationCandidate,undefined);
  assert.deepEqual(calls.slice(-2).map(c=>c.path),['/rest/v1/rpc/food_diary_register_store_at','/rest/v1/rpc/food_diary_register_store']);
  assert.deepEqual(calls.at(-1).body,{name_input:'A',address_input:'B'});
});
