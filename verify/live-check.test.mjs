import {test} from 'node:test';
import assert from 'node:assert/strict';
import {checkLive,status} from '../scripts/check_live.mjs';

const config={
  project:'https://hyvhpdhwvqxlkifgpxnk.supabase.co',key:'sb_publishable_test',
  providers:['google','kakao','custom:naver'],reviewsEnabled:true,naverEnabled:true,
};
function fixture(overrides={}) {
  return async (url,init)=>{
    const {pathname,origin}=new URL(url);
    if(pathname==='/auth/v1/settings'){
      assert.equal(origin,config.project);
      assert.equal(init.method,'GET');
      assert.equal(init.redirect,'error');
      assert.equal(init.headers.apikey,config.key);
      return overrides[pathname]?.()??Response.json({external:{email:true,google:true,kakao:true,'custom:naver':true}});
    }
    assert.equal(origin,'https://food-diary-visits.le850828.workers.dev');
    assert.equal(init.method,'GET');
    assert.equal(init.redirect,'error');
    assert.deepEqual(init.headers,{'cache-control':'no-cache'});
    if(Object.hasOwn(overrides,pathname))return overrides[pathname]();
    if(pathname==='/visit-check/config')return Response.json(config);
    if(pathname==='/v1/search/map-stores')return Response.json({stores:[],truncated:false});
    if(pathname==='/v1/search')return Response.json({stores:[{id:'s',name:'Cafe',address:'City'}]});
    if(pathname==='/v1/ranking-regions')return Response.json({items:[{id:'a'}]});
    if(pathname==='/v1/feed')return Response.json({items:[{visibility:'public'}]});
    return Response.json({code:'UNAUTHORIZED'},{status:401});
  };
}
test('live checks distinguish pending setup from a broken deployment',async()=>{
  assert.equal(status(await checkLive(fixture())),0);
  const pending=await checkLive(fixture({
    '/v1/search/map-stores':()=>Response.json({code:'MAP_STORES_PENDING'},{status:503}),
    '/v1/search':()=>Response.json({code:'GUEST_SEARCH_PENDING'},{status:503}),
    '/v1/ranking-regions':()=>Response.json({items:[]}),
    '/visit-check/config':()=>Response.json({...config,providers:[],reviewsEnabled:false,naverEnabled:false}),
  }));
  assert.equal(status(pending),1);
  assert.equal(pending.filter(r=>r.state==='pending').length,8);
});
test('unexpected responses, private fields and connection errors fail without echoing data',async()=>{
  const results=await checkLive(fixture({
    '/v1/search/map-stores':()=>Response.json({stores:[{id:'a',name:'Cafe',address:'City',lat:37,lon:127,reason:'sensitive'}],truncated:false}),
    '/v1/search':()=>Response.json({stores:[{id:'a',name:'Cafe',address:'City',extra:'sensitive'}]}),
    '/v1/feed':()=>Response.json({items:[{visibility:'public',paidKrw:913288}]}),
    '/v1/visits':()=>Response.json({items:[]}),
    '/v1/me':()=>{throw Error('sensitive');},
    '/v1/ranking-regions':()=>Response.json({items:[]}),
  }));
  assert.equal(status(results),2);
  assert.equal(results.filter(r=>r.state==='fail').length,5);
  assert.doesNotMatch(JSON.stringify(results),/sensitive|913288|sb_publishable/);
});
test('provider buttons cannot prove Supabase readiness and unlisted custom providers stay pending',async()=>{
  const results=await checkLive(fixture({
    '/auth/v1/settings':()=>Response.json({external:{email:true,google:false,kakao:true}}),
  }));
  const states=Object.fromEntries(results.map(r=>[r.label,r.state]));
  assert.equal(states['google 로그인 설정'],'fail');
  assert.equal(states['kakao 로그인 설정'],'pass');
  assert.equal(states['custom:naver 로그인 설정'],'pending');
  assert.equal(status(results),2);
});
test('unexpected project prevents any auth settings request',async()=>{
  let contacted=false;
  const results=await checkLive(fixture({
    '/visit-check/config':()=>Response.json({...config,project:'https://other.example'}),
    '/auth/v1/settings':()=>{contacted=true;throw Error();},
  }));
  assert.equal(status(results),2);
  assert.equal(contacted,false);
});
test('private notes and anonymous favorites must never appear in live results',async()=>{
  const results=await checkLive(fixture({
    '/v1/feed':()=>Response.json({items:[{visibility:'public',privateNote:'sensitive'}]}),
    '/v1/me/favorites':()=>Response.json({ids:['sensitive']}),
  }));
  assert.deepEqual(results.filter(r=>r.state==='fail').map(r=>r.label),['공개 피드 응답','즐겨찾기 비회원 차단']);
  assert.doesNotMatch(JSON.stringify(results),/sensitive/);
});
