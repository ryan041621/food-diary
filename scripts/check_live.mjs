// Anonymous, read-only acceptance checks. Never print response bodies or credentials.
import {readFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';

const origin = 'https://food-diary-visits.le850828.workers.dev';
const publicFields = new Set(['id','name','address','menu','price']);
const privateFields = ['privateNote','private_note','receiptUploadId','paidKrw','receiptId','receiptUrl','latitude','longitude','foodUploadId','storageKey'];
const project = 'https://hyvhpdhwvqxlkifgpxnk.supabase.co';
const providers = ['google','kakao','custom:naver'];

const reviewFields = new Set(['id','memberId','nickname','storeId','storeName','menuId','menuName',
  'stars','tags','body','liked','likeCount','following','visibility','createdAt','photoUrl']);
const onlyFields = (item,fields) => item && typeof item==='object' && !Array.isArray(item) &&
  Object.keys(item).every(k=>fields.has(k));
const noSample = Symbol('no public rows');
function validPublicReview(item) {
  return onlyFields(item,reviewFields) && item.visibility==='public' &&
    ['id','memberId','nickname','storeId','storeName','menuId','menuName'].every(k=>typeof item[k]==='string') &&
    (item.tags==null || (Array.isArray(item.tags) && item.tags.every(t=>typeof t==='string'))) &&
    (item.body==null || typeof item.body==='string') &&
    Number.isInteger(item.stars) && item.stars>=1 && item.stars<=5 &&
    item.photoUrl===origin+'/v1/reviews/'+encodeURIComponent(item.id)+'/photo';
}

const rankFields = new Set(['memberId','nickname','rank','xp']);
function validStandings(data,past) {
  if (!onlyFields(data,new Set(['entries','updatedAt','settlement']))) return false;
  const {entries,updatedAt,settlement}=data;
  if (!Array.isArray(entries) || typeof updatedAt!=='string' || !Number.isFinite(Date.parse(updatedAt)) ||
      settlement!==(past?'final':'open')) return false;
  // Anonymous national rankings have no per-viewer gaps. Equal scores share rank.
  const seen = new Set();
  let score=Infinity, place=0;
  for (const [index,row] of entries.entries()) {
    if (!onlyFields(row,rankFields) || typeof row.nickname!=='string' ||
        typeof row.memberId!=='string' || seen.has(row.memberId) ||
        !Number.isSafeInteger(row.xp) || row.xp<=0 || row.xp>score) return false;
    seen.add(row.memberId);
    if (row.xp!==score) place=index+1;
    if (row.rank!==place) return false;
    score=row.xp;
  }
  // A past period is used only to check settlement, not as a sample of scores.
  return past || entries.length>0 ? true : noSample;
}

export async function checkLive(request = fetch, compareBuild = false, {release=false}={}) {
  const results = [];
  async function check(label, path, verify) {
    try {
      const response = await request(origin + path, {
        method:'GET', redirect:'error', signal:AbortSignal.timeout(15000),
        headers:{'cache-control':'no-cache'},
      });
      const state = await verify(response);
      if(state===noSample) {
        results.push({label,state:'pending',reason:'sample'});
        return;
      }
      results.push({label, state:state === 'pending' ? state : state === true ? 'pass' : 'fail'});
    } catch {
      results.push({label,state:'fail'});
    }
  }

  if (compareBuild) {
    const files=['index.html','main.dart.js'];
    if(release) files.push('flutter_bootstrap.js','capture.js','naver-map.html');
    for (const name of files) {
      await check(name,name==='index.html'?'/':'/'+name,async response =>
        response.status===200 && Buffer.from(await response.arrayBuffer()).equals(
          await readFile(new URL('../app/build/web/'+name,import.meta.url))));
    }
    // 메뉴판 글자 인식은 Worker 정적 자산에서 받는다(scripts/fetch_ocr_assets.mjs)
    for (const [label,file] of [['글자 인식 실행기','ort/ort.wasm.min.mjs'],['글자 검출 모델','models/det.onnx']]) {
      await check(label,'/ocr/'+file,async response =>
        response.status===200 && Buffer.from(await response.arrayBuffer()).equals(
          await readFile(new URL('../.ocr-assets/ocr/'+file,import.meta.url))));
    }
  }
  let config;
  await check('앱 설정','/visit-check/config',async response=>{
    const data=await response.json();
    if(response.status!==200 || data.project!==project ||
       !data.key?.startsWith('sb_publishable_') || !Array.isArray(data.providers) ||
       typeof data.reviewsEnabled!=='boolean' || typeof data.naverEnabled!=='boolean') return false;
    config=data;
    return true;
  });
  if(config) {
    for(const [label,enabled] of [
      ['사진 저장 설정',config.reviewsEnabled],['네이버 검색 설정',config.naverEnabled],

    ]) results.push({label,state:enabled?'pass':'pending'});
    // Only the pinned project receives its own publishable key. Never follow redirects.
    let external;
    try {
      const response=await request(project+'/auth/v1/settings',{
        method:'GET',redirect:'error',signal:AbortSignal.timeout(15000),
        headers:{'cache-control':'no-cache',apikey:config.key},
      });
      if(response.status===200) external=(await response.json()).external;
    } catch { /* No error text or credentials in output. */ }
    results.push({label:'이메일 로그인 설정',state:external?.email===true?'pass':'fail'});
    for(const name of providers) {
      const visible=config.providers.includes(name);
      const active=external?.[name];
      // Custom providers may be absent from the public settings response.
      const state=!visible ? 'pending' : active===true ? 'pass'
        : name==='custom:naver' && active===undefined ? 'pending' : 'fail';
      results.push({label:name+' 로그인 설정',state});
    }
  }
  if(release && config) {
    results.push({label:'간판 사진 심사 저장소',state:config.reviewsEnabled && config.photoPilot===false?'pass':'pending'});
  }
  await check('비회원 전체 검색',release?'/v1/search?q=집':'/v1/search?q=카페',async response=>{
    const data=await response.json();
    if(response.status===503 && data.code==='GUEST_SEARCH_PENDING') return 'pending';
    if(release && !onlyFields(data,new Set(['stores']))) return false;
    if(release && response.status===200 && Array.isArray(data.stores) && !data.stores.length) return noSample;
    return response.status===200 && Array.isArray(data.stores) && data.stores.length<=20 &&
      data.stores.every(s=>typeof s.id==='string' && typeof s.name==='string' &&
        typeof s.address==='string' && Object.keys(s).every(k=>publicFields.has(k)));
  });
  await check('주변 식당 공개 목록','/v1/search/map-stores',async response=>{
    const data=await response.json();
    if(response.status===503 && data.code==='MAP_STORES_PENDING') return 'pending';
    if(release && !onlyFields(data,new Set(['stores','truncated']))) return false;
    if(release && response.status===200 && typeof data.truncated==='boolean' &&
       Array.isArray(data.stores) && !data.stores.length) return noSample;
    const allowed=new Set(['id','name','address','lat','lon']);
    return response.status===200 && typeof data.truncated==='boolean' &&
      Array.isArray(data.stores) && data.stores.length<=1000 &&
      data.stores.every(s=>Object.keys(s).every(k=>allowed.has(k)) &&
        ['id','name','address'].every(k=>typeof s[k]==='string') &&
        Number.isFinite(s.lat) && s.lat>=32 && s.lat<=39 &&
        Number.isFinite(s.lon) && s.lon>=124 && s.lon<=132);
  });
  await check('지역 등록','/v1/ranking-regions',async response=>{
    const {items}=await response.json();
    if(response.status!==200 || !Array.isArray(items)) return false;
    return items.length ? true : 'pending';
  });
  await check('공개 피드 응답','/v1/feed',async response=>{
    const data=await response.json();
    if(response.status!==200 || !Array.isArray(data.items)) return false;
    if(!release) return data.items.every(item=>item.visibility==='public' && !privateFields.some(k=>k in item));
    if(!onlyFields(data,new Set(['items','nextCursor'])) || !data.items.every(validPublicReview)) return false;
    return data.items.length ? true : noSample;
  });
  if(release) {
    for(const [label,period] of [['주간','week'],['월간','month'],['전체','all']]) {
      await check(label+' 랭킹','/v1/rankings?period='+period,async response=>
        response.status===200 && validStandings(await response.json(),false));
    }
    // A fixed closed period avoids races around the KST week boundary.
    await check('과거 주간 정산 상태','/v1/rankings?period=week&asOf=2020-01-01',async response=>
      response.status===200 && validStandings(await response.json(),true));
  }
  for(const [label,path] of [['프로필','me'],['즐겨찾기','me/favorites'],['성장 기록','me/progress'],['방문','visits'],
    ['영수증','receipts/12345678-1234-4234-8234-123456789abc'],['신고 관리','admin/reports']]) {
    await check(label+' 비회원 차단','/v1/'+path,async response=>
      response.status===401 && (await response.json()).code==='UNAUTHORIZED');
  }
  return results;
}

export function status(results) {
  return results.some(r=>r.state==='fail')?2:results.some(r=>r.state==='pending')?1:0;
}

if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  const results=await checkLive(fetch,process.argv.includes('--compare-build'),{release:process.argv.includes('--release')});
  for(const {state,label,reason} of results) {
    console.log(reason==='sample'?'표본 대기':{fail:'실패',pending:'대기',pass:'통과'}[state],label);
  }
  process.exitCode=status(results);
}
