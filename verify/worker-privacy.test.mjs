import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {Miniflare} from 'miniflare';

const visit = crypto.randomUUID(), member = crypto.randomUUID(), photo = crypto.randomUUID();
const gps = {latitude:12.348217, longitude:15.672913, accuracyM:17, uploadId:photo, captureToken:crypto.randomUUID()};
const payment = {storeId:crypto.randomUUID(), recordedDate:'2026-01-02', paidKrw:8912345};
const path = 'receipt/'+member+'/'+photo+'.png';
const auth = 'Bearer private-session-fixture';
const key = crypto.randomUUID();
const bindings = {
  SUPABASE_URL:'https://fixture.supabase.co', SUPABASE_PUBLISHABLE_KEY:'sb_publishable_fixture',
  DIARY_PILOT_TOKEN:'e'.repeat(64), NAVER_SEARCH_ENABLED:'true', NAVER_BUDGET_KEY:'b'.repeat(64),
  NAVER_CLIENT_ID:'fixture-client', NAVER_CLIENT_SECRET:'fixture-private-secret',
};
const markers = [visit,member,photo,gps.latitude,gps.longitude,gps.captureToken,payment.paidKrw,
  payment.storeId,path,auth.slice(7),key,'fixture-query','fixture-private-secret',
  bindings.DIARY_PILOT_TOKEN,bindings.NAVER_BUDGET_KEY,'private-upstream-detail'];
const sensitive = markers.join(' ');
function checkPrivate(text) {
  // Never print the captured text on failure.
  assert.equal(markers.some(value=>text.includes(value)),false,'Private marker found');
}

// Exercise the exported scheduled handler without enabling a live trigger or a bucket.
const harness = `
import api from './supabase.mjs';
export default {
  async fetch(request,env) {
    const route=new URL(request.url).pathname;
    if (!route.startsWith('/fixture/')) return api.fetch(request,env);
    const storage={
      get:async()=>null,
      list:async()=>{
        if(route==='/fixture/outage') throw Error(env.OBJECT_PATH);
        return {objects:[{key:env.OBJECT_PATH,uploaded:new Date(0)}],truncated:false};
      }
    };
    try {
      await api.scheduled({}, {...env,FOOD_PHOTOS:storage,PHOTO_SIGNING_KEY:env.DIARY_PILOT_TOKEN,
        PHOTO_CLEANUP_MODE:'preview',PHOTO_CLEANUP_DAYS:'7'});
      return new Response(null,{status:204});
    } catch (error) {
      return new Response(error.message,{status:503});
    }
  }
};`;

test('QA-105 hosted Worker keeps personal data out of runtime logs and failures', async t => {
  const modules = await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','public-restaurants.mjs','photo-cleanup.mjs','visit-check.html']
    .map(async path=>({path,type:path.endsWith('.html')?'Text':'ESModule',
      contents:await readFile(new URL('../worker/'+path,import.meta.url),'utf8')})));
  const output = [];
  const calls = [];
  let failure = 0, redirectCleanup = false;
  const worker = new Miniflare({
    compatibilityDate:'2026-07-30',
    modules:[{path:'harness.mjs',type:'ESModule',contents:harness},...modules],
    bindings:{...bindings,OBJECT_PATH:path},
    handleRuntimeStdio(stdout,stderr) {
      for (const stream of [stdout,stderr]) stream.on('data',chunk=>output.push(chunk));
    },
    async outboundService(req) {
      const rpc = new URL(req.url).pathname.split('/').at(-1);
      const data = req.method==='POST' ? await req.json() : {};
      calls.push({rpc,data,auth:req.headers.get('authorization')});
      if (rpc==='food_diary_reserve_naver') return Response.json('reserved');
      if (rpc==='food_diary_receipt_owner') return Response.json(member);
      if (rpc==='food_diary_cleanup_batch') return redirectCleanup
        ? Response.redirect('https://redirect.invalid/unexpected',307) : Response.json([path]);
      if (failure) return new Response(sensitive,{status:failure});
      if (rpc==='food_diary_pilot_object') return Response.json({image:btoa('fixture-image')});
      if (rpc==='food_diary_pilot_verify') return Response.json({verification:'verified'});
      if (rpc==='food_diary_create_visit') return Response.json({id:visit});
      if (rpc==='local') return Response.json({items:[]});
      return new Response(null,{status:500});
    },
  });
  t.after(async () => {
    await worker.dispose();
    const logs = Buffer.concat(output).toString();
    checkPrivate(logs);
    // A positive control: an empty capture must never pass.
    const summary = JSON.stringify({mode:'preview',scanned:1,eligible:1,more:false});
    assert.equal(logs.trim()===summary,true,'Expected exactly one maintenance summary');
  });
  const call = (route,method='GET',body) => worker.dispatchFetch('http://localhost/'+route,{
    method,headers:{authorization:auth,'idempotency-key':key,'x-request-id':key,'content-type':'application/json'},
    body:JSON.stringify(body),
  });
  const failed = async (response,status) => {
    assert.equal(response.status,status);
    assert.match(response.headers.get('cache-control'),/no-store/);
    const body = await response.text();
    checkPrivate(body+JSON.stringify([...response.headers]));
    assert.deepEqual(Object.keys(JSON.parse(body)).sort(),['code','message','requestId']);
  };
  const create = () => call('v1/visits','POST',payment);
  const verify = () => call('v1/visits/'+visit+'/verification','PUT',gps);
  const receipt = () => call('v1/receipts/'+photo);
  const search = () => call('v1/search/naver?q=fixture-query');
  await t.test('successful payment, GPS, receipt and search reach simulated providers',async()=>{
    assert.equal((await create()).status,201);
    assert.equal(calls.at(-1).data.paid_krw_input,payment.paidKrw);
    assert.equal(calls.at(-1).auth,auth);
    assert.equal((await verify()).status,200);
    assert.equal(calls.at(-1).data.lat_input,gps.latitude);
    assert.equal(calls.at(-1).data.lon_input,gps.longitude);
    assert.equal(calls.at(-1).data.token_input,gps.captureToken);
    assert.equal(await (await receipt()).text(),'fixture-image');
    assert.equal(calls.at(-1).data.object_path,path);
    assert.equal((await search()).status,200);
    assert.equal(calls.at(-1).rpc,'local');
  });
  await t.test('rejected requests, provider failures and malformed responses use safe errors',async()=>{
    const count = calls.length;
    await failed(await call('v1/visits','POST',{...payment,extra:sensitive}),400);
    assert.equal(calls.length,count);
    failure=401;
    await failed(await create(),401);
    failure=409;
    await failed(await verify(),409);
    failure=500;
    await failed(await receipt(),503);
    await failed(await search(),503);
    failure=200; // Sensitive provider text in place of expected JSON.
    await failed(await create(),503);
  });
  await t.test('scheduled failure is generic and only the preview aggregate is logged',async()=>{
    const outage = await call('fixture/outage');
    assert.equal(outage.status,503);
    assert.equal(await outage.text(),'Photo maintenance failed');
    const before = calls.length;
    redirectCleanup = true;
    const rejected = await call('fixture/preview');
    assert.equal(rejected.status,503);
    assert.equal(await rejected.text(),'Photo maintenance failed');
    assert.equal(calls.length,before+1);
    assert.equal(calls.at(-1).rpc,'food_diary_cleanup_batch');
    redirectCleanup = false;
    assert.equal((await call('fixture/preview')).status,204);
    assert.equal(calls.at(-1).rpc,'food_diary_cleanup_batch');
  });
});
