import { naverEnabled, searchNaver } from './naver.mjs';
import { publicRestaurantsEnabled, searchPublicRestaurants } from './public-restaurants.mjs';
import { cleanPhotos } from './photo-cleanup.mjs';
import { privatePhoto, photoProof, pilotStorage } from './food-photos.mjs';
import checkPage from './visit-check.html';

// PostgREST verifies the user's bearer token. RPCs scope access with auth.uid().
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
// The database validates the vocabulary and returns it as tagOptions.
const validTags = tags => Array.isArray(tags) && tags.length <= 6 &&
  tags.every(t => typeof t === 'string' && t.length > 0 && t.length <= 20) &&
  new Set(tags).size === tags.length;

// Only return the public contract even if an RPC later adds private fields.
function publicReview(item, request) {
  const {id, memberId, nickname, storeId, storeName, menuId, menuName, stars,
    tags, body, liked, likeCount, commentCount, following, visibility, createdAt} = item;
  return {id, memberId, nickname, storeId, storeName, menuId, menuName, stars,
    tags, body, liked, likeCount, commentCount, following, visibility, createdAt,
    photoUrl:new URL('/v1/reviews/'+id+'/photo',request.url).href};
}

export default {
  async scheduled(_controller,env) {
    try { console.log(JSON.stringify(await cleanPhotos(env))); }
    catch { throw Error('Photo maintenance failed'); }
  },
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    const pilot=pilotStorage(env,request);
    if(pilot)env={...env,FOOD_PHOTOS:pilot,PHOTO_SIGNING_KEY:env.DIARY_PILOT_TOKEN};
    if (request.method === 'GET' && path === '/visit-check') {
      return new Response(checkPage, {headers:{
        'content-type':'text/html; charset=utf-8', 'cache-control':'no-store',
        'content-security-policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self' " + new URL(env.SUPABASE_URL).origin + "; form-action 'none'; frame-ancestors 'none'; base-uri 'none'",
      }});
    }
    if (request.method === 'GET' && path === '/visit-check/config') {
      if (!env.SUPABASE_PUBLISHABLE_KEY?.startsWith('sb_publishable_')) return new Response(null, {status:503});
      const ready=pilot?await pilot.ready():!!env.FOOD_PHOTOS && /^[a-f0-9]{64}$/.test(env.PHOTO_SIGNING_KEY ?? '');
      return Response.json({project:new URL(env.SUPABASE_URL).origin, key:env.SUPABASE_PUBLISHABLE_KEY,
        providers:['kakao','google','custom:naver','apple'].filter(p=>(env.OAUTH_PROVIDERS??'').split(',').map(x=>x.trim()).includes(p)),
        naverEnabled:naverEnabled(env),
        publicRestaurantsEnabled:publicRestaurantsEnabled(env),
        reviewsEnabled:ready,photoPilot:!!pilot && ready},{headers:{'cache-control':'no-store'}});
    }
    const menuRoute = /^\/v1\/stores\/([^/]+)\/menus(\/votes)?$/.exec(path);
    const menus = menuRoute && uuid.test(menuRoute[1]) && (request.method === 'POST' || (!menuRoute[2] && request.method === 'GET'));
    const register = request.method === 'POST' && path === '/v1/stores';
    const mapStores = request.method === 'GET' && path === '/v1/search/map-stores';
    const search = request.method === 'GET' && path === '/v1/search';
    const beginWithdrawal=request.method==='POST' && path==='/v1/me/withdrawal-challenge';
    const withdraw=request.method==='PUT' && path==='/v1/me/withdrawal';
    const profile = ['GET','PUT'].includes(request.method) && path === '/v1/me';
    const progress = request.method === 'GET' && path === '/v1/me/progress';
    const list = request.method === 'GET' && path === '/v1/visits';
    const create = request.method === 'POST' && path === '/v1/visits';
    const id = path.split('/').at(-1);
    const evidence = ['GET','PUT'].includes(request.method) && path==='/v1/store-evidence/'+id && uuid.test(id);
    const submitStore = request.method==='POST' && path==='/v1/store-submissions';
    const requests = request.method==='GET' && ['/v1/store-submissions','/v1/admin/store-submissions'].includes(path);
    const decideStore = request.method==='PUT' && path==='/v1/admin/store-submissions/'+id && uuid.test(id);
    const location = ['GET','PUT'].includes(request.method) && path==='/v1/admin/store-locations/'+id && uuid.test(id);
    const revisits = request.method==='GET' && path==='/v1/admin/revisits';
    const decideRevisit = request.method==='PUT' && path==='/v1/admin/revisits/'+id && uuid.test(id);
    const storeDetail = request.method==='GET' && path==='/v1/stores/'+id && uuid.test(id);
    const storeAction = request.method==='POST' && path==='/v1/admin/stores/'+id && uuid.test(id);
    const history = request.method==='GET' && path==='/v1/admin/stores';
    const read = request.method === 'GET' && path === '/v1/visits/' + id && uuid.test(id);
    const requestId = crypto.randomUUID();
    const error = (status, code, message) => Response.json({code, message, requestId}, {status,headers:{'cache-control':'no-store'}});
    if(request.method==='GET' && path==='/v1/search/naver') return searchNaver(request,env,error);
    if(request.method==='GET' && path==='/v1/search/public-restaurants') return searchPublicRestaurants(request,env,error);
    const photo = ['GET','PUT'].includes(request.method) && path === '/v1/food-photos/' + id && uuid.test(id);
    const board = ['GET','PUT'].includes(request.method) && path==='/v1/menu-boards/'+id && uuid.test(id);
    const receipt = ['GET','PUT'].includes(request.method) && path==='/v1/receipts/'+id && uuid.test(id);
    const expense = request.method==='PATCH' && path==='/v1/visits/'+id && uuid.test(id);
    const submitMenu = request.method==='POST' && path==='/v1/menu-submissions';
    const menuQueue = request.method==='GET' && path==='/v1/admin/menus';
    const decideMenu = request.method==='POST' && path==='/v1/admin/menus/'+id && uuid.test(id);
    const saveReview = request.method === 'POST' && path === '/v1/reviews';
    const changeReview = ['PATCH','DELETE'].includes(request.method) && path === '/v1/reviews/'+id && uuid.test(id);
    const reviewVisit = request.method === 'GET' && /^\/v1\/visits\/([^/]+)\/reviews$/.exec(path)?.[1];
    const reviews = reviewVisit && uuid.test(reviewVisit);
    const feed = request.method === 'GET' && path === '/v1/feed';
    const detail = request.method === 'GET' && /^\/v1\/reviews\/([^/]+)(\/photo)?$/.exec(path);
    const publicRead = feed || (detail && uuid.test(detail[1]));
    const reaction = ['PUT','DELETE'].includes(request.method) &&
      /^\/v1\/(members|reviews)\/([^/]+)\/(follow|like)$/.exec(path);
    const commentId = ['GET','POST'].includes(request.method) && /^\/v1\/reviews\/([^/]+)\/comments$/.exec(path)?.[1];
    const report = request.method === 'POST' && path === '/v1/reports';
    const listComments = commentId && request.method === 'GET';
    const social = reaction || commentId || report;
    if ((reaction && (!uuid.test(reaction[2]) || (reaction[1]==='members') !== (reaction[3]==='follow')))
      || (commentId && !uuid.test(commentId))) return error(400,'VALIDATION_ERROR','대상을 확인해 주세요.');
    const block = ['PUT','DELETE'].includes(request.method) && /^\/v1\/members\/([^/]+)\/block$/.exec(path)?.[1];
    const blocks = request.method === 'GET' && path === '/v1/me/blocks';
    if (block && !uuid.test(block)) return error(400,'VALIDATION_ERROR','대상을 확인해 주세요.');
    const adminList = request.method==='GET' && path==='/v1/admin/reports';
    const moderate = request.method==='POST' && /^\/v1\/admin\/reports\/([^/]+)\/actions$/.exec(path)?.[1];
    const pendingCounts=request.method==='GET' && path==='/v1/admin/pending';
    const locationReports=request.method==='GET' && path==='/v1/admin/location-reports';
    const notices=request.method==='GET' && ['/v1/me/sanctions','/v1/admin/appeals'].includes(path);
    const appeal=request.method==='POST' && path==='/v1/appeals';
    const resolveAppeal=request.method==='POST' && /^\/v1\/admin\/appeals\/([^/]+)\/actions$/.exec(path)?.[1];
    const capture = request.method==='POST' && /^\/v1\/visits\/([^/]+)\/capture-token$/.exec(path)?.[1];
    const verify = request.method==='PUT' && /^\/v1\/visits\/([^/]+)\/verification$/.exec(path)?.[1];
    const ranking = request.method==='GET' && path==='/v1/rankings';
    const regions = request.method==='GET' && path==='/v1/ranking-regions';
    const budget=request.method==='PUT' && path==='/v1/me/budget';
    const favoriteDetails=request.method==='PUT' && path==='/v1/me/favorite-details';
    const favorites=['GET','PUT'].includes(request.method) && path==='/v1/me/favorites';
    const changeVisit=['PUT','DELETE'].includes(request.method) && path==='/v1/visits/'+id && uuid.test(id);
    if (!favoriteDetails && !budget && !favorites && !changeVisit && !withdraw && !beginWithdrawal && !evidence && !submitStore && !requests && !decideStore && !location && !revisits && !decideRevisit && !storeDetail && !storeAction && !history && !receipt && !expense && !board && !submitMenu && !menuQueue && !decideMenu && !ranking && !regions && !uuid.test(capture || verify) && !notices && !appeal && !resolveAppeal && !adminList && !pendingCounts && !locationReports && !moderate && !social && !publicRead && !blocks && !block && !profile && !progress && !reviews && !saveReview && !changeReview && !photo && !menus && !register && !create && !mapStores && !search && !list && !read) return error(404, 'NOT_FOUND', '경로를 확인해 주세요.');
    const authorization = request.headers.get('authorization');
    if (((!mapStores && !search && !storeDetail && !ranking && !regions && !publicRead && !listComments) || authorization !== null) && !/^Bearer \S+$/i.test(authorization ?? '')) return error(401, 'UNAUTHORIZED', '로그인이 필요합니다.');
    if(pilot && (evidence || submitStore)) return error(503,'PHOTO_DISABLED','식당 사진 심사는 준비 중입니다.');
    if (photo || board || receipt || evidence) {
      try { return await privatePhoto(request,env,id.toLowerCase(),error,evidence?"store":receipt?"receipt":board?"menu":"food"); }
      catch (e) {
        if(pilot && e.status===413)return error(413,'PHOTO_LIMIT','사진 테스트 용량을 초과했어요. 작은 사진으로 다시 시도해 주세요.');
        if(pilot && e.status===409)return error(409,'UPLOAD_CLOSED','만료된 사진이에요. 다시 선택해 주세요.');
        return error(503,'PHOTO_UNAVAILABLE','사진 저장소에 연결할 수 없어요.'); }
    }
    let payload = list ? {} : {visit_id: id};
    let rpc;
    if (budget) {
      const data=await request.json().catch(()=>null);
      if (typeof data?.month!=='string' || !/^[1-9][0-9]{3}-(0[1-9]|1[0-2])$/.test(data.month) ||
          !Number.isInteger(data.version) || data.version<0 || data.version>2147483646 ||
          (data.amount!==null && (!Number.isInteger(data.amount) || data.amount<1 || data.amount>999999999)))
        return error(400,'VALIDATION_ERROR','예산과 적용 월을 확인해 주세요.');
      rpc='food_diary_set_budget';
      payload={month_input:data.month,amount_input:data.amount,version_input:data.version};
    }
    if (favoriteDetails) {
      const d=await request.json().catch(()=>null);
      if (!uuid.test(d?.storeId) || !uuid.test(d.revision) || !['saved','want','again'].includes(d.plan)
          || typeof d.tags!=='string' || [...d.tags].length>100 || typeof d.note!=='string'
          || [...d.note].length>500 || typeof d.remove!=='boolean')
        return error(400,'VALIDATION_ERROR','분류, 태그, 메모를 확인해 주세요.');
      rpc='food_diary_favorite_details';
      payload={store_input:d.storeId,revision_input:d.revision,plan_input:d.plan,
        tags_input:d.tags,note_input:d.note,remove_input:d.remove};
    }
    if (favorites) {
      rpc='food_diary_favorites';
      payload={store_input:null,saved_input:null};
      if (request.method==='PUT') {
        const data=await request.json().catch(()=>null);
        if (!uuid.test(data?.storeId) || typeof data.saved!=='boolean')
          return error(400,'VALIDATION_ERROR','식당을 다시 선택해 주세요.');
        payload={store_input:data.storeId,saved_input:data.saved};
      }
    }
    if (changeVisit) {
      const data=await request.json().catch(()=>null);
      const remove=request.method==='DELETE';
      if (!Number.isInteger(data?.version) || data.version<0 || data.version>2147483646 ||
          (!remove && (!uuid.test(data.storeId) || !/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(data.recordedDate)
          || typeof data.privateNote!=='string' || [...data.privateNote].length>500)))
        return error(400,'VALIDATION_ERROR','방문 날짜와 식당, 메모를 확인해 주세요.');
      rpc='food_diary_change_visit';
      payload={visit_input:id,version_input:data.version,remove_input:remove,
        store_input:remove?null:data.storeId,date_input:remove?null:data.recordedDate,note_input:remove?null:data.privateNote};
    }
    if (revisits) {rpc='food_diary_revisit_queue';payload={};}
    if (location) {rpc='food_diary_location';payload={store_input:id};}
    if (decideRevisit || (location && request.method==='PUT')) {
      const data=await request.json().catch(()=>null);
      const valid=(x,max)=>typeof x==='string' && x.trim() && x.length<=max;
      if (!valid(data?.reason,500)) return error(400,'VALIDATION_ERROR','검토 사유를 확인해 주세요.');
      if (decideRevisit) {
        if (typeof data.approve!=='boolean') return error(400,'VALIDATION_ERROR','심사 결과를 선택해 주세요.');
        rpc='food_diary_decide_revisit';
        payload={visit_input:id,approve_input:data.approve,reason_input:data.reason.trim()};
      } else {
        if (![data.province,data.district,data.town].every(x=>valid(x,80))
          || !Number.isInteger(data.version) || data.version<0 || data.version>2147483646
          || !Number.isFinite(data.latitude) || !Number.isFinite(data.longitude)
          || Math.abs(data.latitude)>90 || Math.abs(data.longitude)>180)
          return error(400,'VALIDATION_ERROR','지역과 좌표를 확인해 주세요.');
        rpc='food_diary_set_location';
        payload={store_input:id,version_input:data.version,lat_input:data.latitude,lon_input:data.longitude,
          province_input:data.province.trim(),district_input:data.district.trim(),town_input:data.town.trim(),reason_input:data.reason.trim()};
      }
    }
    if (storeDetail) {rpc='food_diary_store_detail';payload={store_input:id};}
    if (history) {
      const term=new URL(request.url).searchParams.get('q')??'';
      if (term.length>120) return error(400,'VALIDATION_ERROR','검색어는 120자까지 입력해 주세요.');
      rpc='food_diary_store_history';
      payload={query_input:term};
    }
    if (storeAction) {
      const key=request.headers.get('Idempotency-Key');
      const data=await request.json().catch(()=>null);
      if (!key || key.length<16 || key.length>128 || !['move','merge','close'].includes(data?.action)
        || Object.keys(data).some(k=>!['action','reason','targetId','address'].includes(k))
        || typeof data.reason!=='string' || !data.reason.trim() || data.reason.length>500
        || (data.action==='merge'?(typeof data.targetId!=='string' || !uuid.test(data.targetId)
          || data.targetId.toLowerCase()===id.toLowerCase()):data.targetId!=null)
        || (data.action==='move'?(typeof data.address!=='string' || !data.address.trim() || data.address.length>240):data.address!=null))
        return error(400,'VALIDATION_ERROR','식당과 변경 내용, 검토 사유를 확인해 주세요.');
      rpc='food_diary_store_action';
      payload={source_input:id,action_input:data.action,target_input:data.targetId??null,
        address_input:data.address?.trim()??null,reason_input:data.reason.trim(),key_input:key};
    }
    if (ranking || regions) {
      const params=new URL(request.url).searchParams;
      const region=params.get(regions?'parentId':'regionId');
      const period=params.get('period');
      const day=params.get('asOf');
      if ((region!==null && !uuid.test(region)) ||
          (ranking && (!['week','month','all'].includes(period) ||
          (day!==null && (!/^\d{4}-\d{2}-\d{2}$/.test(day) || !Number.isFinite(Date.parse(day))
          || new Date(day).toISOString().slice(0,10)!==day)))))
        return error(400,'VALIDATION_ERROR','랭킹 기간과 지역을 확인해 주세요.');
      rpc=regions?'food_diary_regions':'food_diary_rankings';
      payload=regions?{parent_input:region}:{period_input:period,region_input:region,date_input:day};
    }
    if (adminList) {
      const params = new URL(request.url).searchParams;
      const status = params.get('status') ?? 'pending';
      const cursor = params.get('cursor');
      if (!['pending','closed'].includes(status) || (cursor !== null && !/^[1-9][0-9]{0,17}$/.test(cursor)))
        return error(400,'VALIDATION_ERROR','조회 조건을 확인해 주세요.');
      rpc='food_diary_admin_reports';
      payload={status_input:status,cursor_input:cursor};
    }
    if (pendingCounts) { rpc='food_diary_admin_pending'; payload={}; }
    if (locationReports) { rpc='food_diary_location_reports'; payload={}; }
    if (notices) {
      rpc='food_diary_sanctions';
      payload={admin_input:path==='/v1/admin/appeals'};
    }
    if (appeal || resolveAppeal || moderate) {
      const key=request.headers.get('Idempotency-Key');
      const data=await request.json().catch(()=>null);
      const invalid=()=>error(400,'VALIDATION_ERROR','조치와 사유를 확인해 주세요.');
      if (!key || key.length<16 || key.length>128 || typeof data?.reason!=='string'
        || !data.reason.trim() || [...data.reason.trim()].length>1000) return invalid();
      payload={reason_input:data.reason.trim(),key_input:key};
      if (appeal) {
        if (typeof data.sanctionId!=='string' || !uuid.test(data.sanctionId)
          || Object.keys(data).some(k=>!['sanctionId','reason'].includes(k))) return invalid();
        rpc='food_diary_appeal';
        payload.sanction_input=data.sanctionId;
      } else {
        const actions=resolveAppeal?['accept','reject']:['dismiss','hide','restore','hold_xp','release_xp','warn','restrict','revoke_xp'];
        if (!uuid.test(moderate || resolveAppeal) || !actions.includes(data.action)
          || !Number.isInteger(data.expectedVersion) || data.expectedVersion<1 || data.expectedVersion>=2147483647
          || Object.keys(data).some(k=>!['action','reason','expectedVersion','days'].includes(k))) return invalid();
        if (data.action==='restrict') {
          if (!Number.isInteger(data.days) || data.days<1 || data.days>365) return invalid();
        } else if (data.days!=null) return invalid();
        payload.action_input=data.action;
        payload.version_input=data.expectedVersion;
        if (resolveAppeal) {
          rpc='food_diary_decide_appeal';
          payload.appeal_input=resolveAppeal;
        } else {
          payload.report_input=moderate;
          rpc=['hold_xp','release_xp'].includes(data.action)?'food_diary_hold_xp':'food_diary_moderate';
          if (['warn','restrict','revoke_xp'].includes(data.action)) {
            rpc='food_diary_sanction';
            payload.days_input=data.days ?? null;
          }
        }
      }
    }
    if (reaction) {
      rpc='food_diary_react';
      payload={kind_input:reaction[3],target_input:reaction[2],enabled_input:request.method==='PUT'};
    } else if (listComments) {
      rpc='food_diary_comments';
      payload={review_input:commentId,cursor_input:new URL(request.url).searchParams.get('cursor')};
    } else if (report || commentId) {
      const key = request.headers.get('Idempotency-Key');
      const data = await request.json().catch(()=>null);
      const value = report ? data?.reason : data?.body;
      const fields = report ? ['entityType','entityId','reason'] : ['body'];
      if (!key || key.length<16 || key.length>128 || typeof value!=='string' || !value.trim()
        || [...value.trim()].length>(report?1000:500) || Object.keys(data).some(k=>!fields.includes(k))
        || (report && (!['review','comment','member','store','menu'].includes(data.entityType)
          || typeof data.entityId!=='string' || !uuid.test(data.entityId))))
        return error(400,'VALIDATION_ERROR','입력 내용을 확인해 주세요.');
      rpc=report?'food_diary_report':'food_diary_comment';
      payload=report?{kind_input:data.entityType,target_input:data.entityId,reason_input:value.trim(),key_input:key}
        :{review_input:commentId,body_input:value.trim(),key_input:key};
    }
    if (publicRead) {
      const params = new URL(request.url).searchParams;
      const region = feed ? params.get('regionId') : null;
      const cursor = feed ? params.get('cursor') : null;
      const query = feed ? params.get('q') : null;
      if ((region !== null && !uuid.test(region)) || cursor?.length > 100 || query?.length > 120)
        return error(400,'VALIDATION_ERROR','피드 검색 조건을 확인해 주세요.');
      rpc = 'food_diary_feed';
      payload = {review_input:detail?.[1] ?? null,region_input:region,cursor_input:cursor,query_input:query};
    }
    if (blocks) { rpc = 'food_diary_blocks'; payload = {}; }
    if (block) {
      rpc = 'food_diary_block';
      payload = {member_input:block,enabled_input:request.method==='PUT'};
    }
    if (beginWithdrawal || withdraw) {
      const data=await request.json().catch(()=>null);
      if(beginWithdrawal){
        const key=request.headers.get('Idempotency-Key');
        if(!key || key.length<16 || key.length>128 || !data || Object.keys(data).length)
          return error(400,'VALIDATION_ERROR','탈퇴 요청을 다시 시작해 주세요.');
        rpc='food_diary_begin_withdrawal';
        payload={};
      } else {
        if(typeof data?.challenge!=='string' || !uuid.test(data.challenge) || data.confirm!==true || Object.keys(data).length!==2)
          return error(400,'VALIDATION_ERROR','탈퇴 확인이 필요합니다.');
        rpc='food_diary_withdraw';
        payload={challenge_input:data.challenge};
      }
    }
    if (profile) {
      rpc = 'food_diary_profile';
      payload = {};
      if (request.method === 'PUT') {
        const data = await request.json().catch(()=>null);
        const validText = (value,max) => typeof value === 'string' &&
          [...value.trim()].length <= max && !/[\u0000-\u001f\u007f]/.test(value);
        if (!data || Object.keys(data).some(k=>!['nickname','favoriteFood','activityRegion','regionId'].includes(k))
          || !validText(data.nickname,30) || !data.nickname.trim()
          || [data.favoriteFood,data.activityRegion].some(v=>v!=null && !validText(v,80))
          || (data.regionId!=null && (typeof data.regionId!=='string' || !uuid.test(data.regionId))))
          return error(400,'VALIDATION_ERROR','닉네임은 1~30자, 선택 항목은 80자 이내로 입력해 주세요.');
        rpc = 'food_diary_put_profile';
        payload = {nickname_input:data.nickname.trim(),favorite_input:data.favoriteFood?.trim() || null,
          region_input:data.activityRegion?.trim() || null,region_id_input:data.regionId ?? null};
      }
    }
    if (progress) { rpc = 'food_diary_progress'; payload = {}; }
    if (list) {
      const month = new URL(request.url).searchParams.get('month');
      if (month !== null) {
        if (!/^[1-9][0-9]{3}-(0[1-9]|1[0-2])$/.test(month))
          return error(400, 'VALIDATION_ERROR', '조회할 연도와 월을 확인해 주세요.');
        payload = {month_input:month};
        rpc = 'food_diary_calendar';
      } else {
        rpc = 'food_diary_recent_visits';
      }
    }
    if (menus) {
      payload = {store_input:menuRoute[1]};
      rpc = 'food_diary_store_menus';
      if (menuRoute[2]) {
        const vote = await request.json().catch(() => null);
        if (!uuid.test(vote?.candidateId) || typeof vote?.agrees !== 'boolean') {
          return error(400, 'VALIDATION_ERROR', '확인할 메뉴와 의견을 확인해 주세요.');
        }
        rpc = 'food_diary_vote_menu';
        payload.candidate_input = vote.candidateId;
        payload.agrees_input = vote.agrees;
      } else if (request.method === 'POST') {
        const data = await request.json().catch(() => null);
        if (typeof data?.name !== 'string' || !data.name.trim() || data.name.length > 120)
          return error(400, 'VALIDATION_ERROR', '메뉴 이름을 확인해 주세요.');
        payload.name_input = data.name.trim();
        rpc = 'food_diary_propose_menu';
        if (data.priceKrw != null) {
          const key = request.headers.get('Idempotency-Key');
          if (!Number.isInteger(data.priceKrw) || data.priceKrw < 0 || data.priceKrw > 2147483647 ||
              !key || key.length < 16 || key.length > 128) return error(400, 'VALIDATION_ERROR', '메뉴 가격을 확인해 주세요.');
          rpc = 'food_diary_propose_menu_price';
          payload.price_input = data.priceKrw;
          payload.key_input = key;
        }
      }
    }
    if (register) {
      rpc = 'food_diary_register_store';
      const data = await request.json().catch(() => null);
      const name = typeof data?.name === 'string' && data.name.trim();
      const address = typeof data?.address === 'string' && data.address.trim();
      if (!name || !address || name.length > 120 || address.length > 240) {
        return error(400, 'VALIDATION_ERROR', '식당 이름과 주소를 확인해 주세요.');
      }
      payload = {name_input:name, address_input:address};
      // DEV-095: a map-confirmed point is kept only as a location candidate for review.
      // DEV-102: wrongLocation only flags a public-data point for moderator review.
      const {lat, lng, fromPublic, wrongLocation} = data;
      if (lat !== undefined || lng !== undefined || fromPublic !== undefined || wrongLocation !== undefined) {
        if (![lat,lng].every(v => typeof v === 'number' && Number.isFinite(v))
          || lat < 33 || lat > 39 || lng < 124 || lng > 132 || typeof fromPublic !== 'boolean'
          || (wrongLocation !== undefined && (typeof wrongLocation !== 'boolean' || (wrongLocation && !fromPublic)))) {
          return error(400, 'VALIDATION_ERROR', '식당 위치를 지도에서 다시 선택해 주세요.');
        }
        rpc = 'food_diary_register_store_at';
        payload = {...payload, lat_input:lat, lng_input:lng, public_input:fromPublic, ...(wrongLocation ? {wrong_input:true} : {})};
      }
    }
    if (mapStores) {
      if (new URL(request.url).search) return error(400,'INVALID_QUERY','검색 조건은 기기에서만 적용해요.');
      rpc = 'food_diary_map_stores';
      payload = {};
    }
    if (search) {
      rpc = authorization ? 'food_diary_search_stores' : 'food_diary_guest_search';
      const query = new URL(request.url).searchParams.get('q') ?? '';
      if (!authorization && !query.trim()) return error(400,'VALIDATION_ERROR','검색어를 입력해 주세요.');
      if (query.length > 120) return error(400, 'VALIDATION_ERROR', '검색어를 120자 이내로 입력해 주세요.');
      payload = {query_input:query};
    }
    if (create) {
      rpc = 'food_diary_create_visit';
      const data = await request.json().catch(() => null);
      const key = request.headers.get('Idempotency-Key');
      if (!data || Object.keys(data).some(k => !['storeId','paidKrw','recordedDate'].includes(k))
          || !uuid.test(data.storeId) || !/^\d{4}-\d{2}-\d{2}$/.test(data.recordedDate)
          || (data.paidKrw != null && (!Number.isInteger(data.paidKrw) || data.paidKrw < 0 || data.paidKrw > 2147483647))
          || !key || key.length < 16 || key.length > 128) return error(400, 'VALIDATION_ERROR', '방문 입력값을 확인해 주세요.');
      payload = {store_id_input:data.storeId, recorded_date_input:data.recordedDate, paid_krw_input:data.paidKrw ?? null, request_key_input:key};
    }
    try {
      const project = new URL(env.SUPABASE_URL);
      if (project.protocol !== 'https:' || !env.SUPABASE_PUBLISHABLE_KEY) throw Error();
      if (requests) {
        rpc='food_diary_store_requests';
        payload={admin_input:path.startsWith('/v1/admin/')};
      }
      if (submitStore || decideStore) {
        const data=await request.json().catch(()=>null);
        const valid=(s,max)=>typeof s==='string' && s.trim() && s.length<=max;
        if (submitStore) {
          const key=request.headers.get('Idempotency-Key');
          if (!valid(key,128) || key.length<16 || !valid(data?.name,120) || !valid(data.address,240)
            || !Number.isFinite(data.lat) || Math.abs(data.lat)>90 || !Number.isFinite(data.lng) || Math.abs(data.lng)>180
            || typeof data.evidenceUploadId!=='string' || !uuid.test(data.evidenceUploadId))
            return error(400,'VALIDATION_ERROR','식당 정보와 좌표, 증거 사진을 확인해 주세요.');
          const original=data.correctionOf;
          if (original!==undefined && (!uuid.test(original?.id) || !valid(original.name,120) || !valid(original.address,240)
            || (original.name===data.name.trim() && original.address===data.address.trim())))
            return error(400,'VALIDATION_ERROR','기존 식당과 수정할 정보를 확인해 주세요.');
          const photo=data.evidenceUploadId.toLowerCase();
          const proof=await photoProof(request,env,photo,error,false,'store');
          if (proof instanceof Response) return proof;
          rpc='food_diary_submit_store';
          payload={name_input:data.name.trim(),address_input:data.address.trim(),lat_input:data.lat,
            lng_input:data.lng,photo_input:photo,key_input:key,...proof,
            ...(original ? {correction_input:original.id,old_name:original.name,old_address:original.address} : {})};
        } else {
          if (!valid(data?.reason,500) || typeof data.approve!=='boolean')
            return error(400,'VALIDATION_ERROR','검토 사유와 승인 여부를 확인해 주세요.');
          rpc='food_diary_decide_store';
          payload={submission_input:id,approve_input:data.approve,reason_input:data.reason.trim()};
        }
      }
      if (expense) {
        const patch=await request.json().catch(()=>null);
        const version=request.headers.get('If-Match')?.match(/^"(0|[1-9][0-9]{0,9})"$/)?.[1];
        if (!version || Number(version)>2147483647 || !patch || !Object.keys(patch).length
          || Object.keys(patch).some(k=>!['paidKrw','receiptUploadId'].includes(k))
          || (patch.paidKrw!=null && (!Number.isInteger(patch.paidKrw) || patch.paidKrw<0 || patch.paidKrw>2147483647))
          || (patch.receiptUploadId!=null && (typeof patch.receiptUploadId!=='string' || !uuid.test(patch.receiptUploadId))))
          return error(400,'VALIDATION_ERROR','결제액과 영수증 입력을 확인해 주세요.');
        const proof=patch.receiptUploadId
          ? await photoProof(request,env,patch.receiptUploadId.toLowerCase(),error,false,'receipt')
          : {hash_input:null,proof_input:null};
        if (proof instanceof Response) return proof;
        rpc='food_diary_edit_expense';
        payload={visit_input:id,version_input:Number(version),patch_input:patch,...proof};
      }
      if (menuQueue) {
        rpc='food_diary_menu_queue';
        payload={};
      }
      if (decideMenu) {
        const data=await request.json().catch(()=>null);
        const key=request.headers.get('Idempotency-Key');
        if (!key || key.length<16 || key.length>128 || typeof data?.approve!=='boolean' || typeof data.reason!=='string' || !data.reason.trim() || data.reason.length>500)
          return error(400,'VALIDATION_ERROR','결정과 검토 사유를 확인해 주세요.');
        rpc='food_diary_decide_menu';
        payload={candidate_input:id,key_input:key,approve_input:data.approve,reason_input:data.reason.trim()};
      }
      if (submitMenu) {
        const key=request.headers.get('Idempotency-Key');
        const data=await request.json().catch(()=>null);
        const item=data?.candidate;
        const ids=data?.menuBoardUploadIds===undefined?[]:data.menuBoardUploadIds;
        if (!key || key.length<16 || key.length>128 || typeof data?.storeId!=='string' || !uuid.test(data.storeId)
          || typeof item?.name!=='string' || !item.name.trim() || item.name.length>120
          || (item.priceKrw!==null && (!Number.isInteger(item.priceKrw) || item.priceKrw<0 || item.priceKrw>2147483647))
          || !Array.isArray(ids) || ids.length>6 || ids.some(v=>typeof v!=='string' || !uuid.test(v))
          || new Set(ids.map(v=>v.toLowerCase())).size!==ids.length)
          return error(400,'VALIDATION_ERROR','메뉴와 가격, 중복 없는 메뉴판 사진 6장 이하를 확인해 주세요.');
        const boards=[];
        for (const value of ids) {
          const id=value.toLowerCase();
          const proof=await photoProof(request,env,id,error,false,'menu');
          if (proof instanceof Response) return proof;
          boards.push({id,...proof});
        }
        rpc='food_diary_submit_board';
        payload={store_input:data.storeId,name_input:item.name.trim(),price_input:item.priceKrw,boards_input:boards,key_input:key};
      }
      if (capture || verify) {
        const key = request.headers.get('Idempotency-Key');
        if (!key || key.length<16 || key.length>128) return error(400,'VALIDATION_ERROR','요청 키를 확인해 주세요.');
        payload={visit_input:capture || verify,key_input:key};
        rpc='food_diary_capture';
        if (verify) {
          const data=await request.json().catch(()=>null);
          if (!data || Object.keys(data).length!==5 || !uuid.test(data.uploadId) || !uuid.test(data.captureToken)
            || typeof data.uploadId!=='string' || typeof data.captureToken!=='string'
            || ![data.latitude,data.longitude,data.accuracyM].every(Number.isFinite)
            || Math.abs(data.latitude)>90 || Math.abs(data.longitude)>180 || data.accuracyM<0)
            return error(400,'VALIDATION_ERROR','촬영 정보를 확인해 주세요.');
          const proof=pilot ? {} : await photoProof(request,env,data.uploadId.toLowerCase(),error,true);
          if (proof instanceof Response) return proof;
          rpc='food_diary_verify';
          Object.assign(payload,proof,{photo_input:data.uploadId,token_input:data.captureToken,
            lat_input:data.latitude,lon_input:data.longitude,accuracy_input:data.accuracyM});
        }
      }
      if (reviews) {
        rpc = 'food_diary_visit_reviews';
        payload = {visit_input:reviewVisit};
      }
      if (changeReview) {
        rpc = 'food_diary_change_review';
        let action = 'delete';
        if (request.method === 'PATCH') {
          const data=await request.json().catch(()=>null);
          if(data && Object.hasOwn(data,'stars')){
            const valid=n=>Number.isInteger(n)&&n>=1&&n<=5;
            if(!valid(data.stars)||!valid(data.oldStars)||typeof data.body!=='string'||data.body.length>1000||
              (data.oldBody!=null && (typeof data.oldBody!=='string'||data.oldBody.length>1000)) ||
              (('tags' in data || 'oldTags' in data) && (!validTags(data.tags) || !validTags(data.oldTags))) ||
              Object.keys(data).some(k=>!['stars','body','oldStars','oldBody','tags','oldTags'].includes(k)))
              return error(400,'VALIDATION_ERROR','별점과 한줄평을 확인해 주세요.');
            rpc='food_diary_edit_review';
            payload={review_input:id,stars_input:data.stars,body_input:data.body.trim(),old_stars:data.oldStars,old_body:data.oldBody??null};
            if (data.tags) {
              rpc='food_diary_edit_tagged_review';
              Object.assign(payload,{tags_input:data.tags,old_tags:data.oldTags});
            }
          }else{
            action=data?.visibility;
            if (!['private','public'].includes(action) || Object.keys(data).length!==1) return error(400,'VALIDATION_ERROR','공개 범위를 선택해 주세요.');
          }
        }
        if(rpc==='food_diary_change_review')payload = {review_input:id,action_input:action};
      }
      if (saveReview) {
        const data = await request.json().catch(()=>null);
        const key = request.headers.get('Idempotency-Key');
        // UI-060: a typed name replaces menuId for a private review only.
        const typed = data != null && Object.hasOwn(data,'menuName');
        if (!data || Object.keys(data).some(k=>!['visitId','menuId','menuName','foodUploadId','stars','body','visibility','tags'].includes(k))
          || (Object.hasOwn(data,'tags') && !validTags(data.tags))
          || ![data.visitId,...(typed?[]:[data.menuId]),data.foodUploadId].every(v=>typeof v === 'string' && uuid.test(v))
          || (typed && (Object.hasOwn(data,'menuId') || data.visibility!=='private' || typeof data.menuName!=='string'
            || !data.menuName.trim() || [...data.menuName.trim()].length>120))
          || !Number.isInteger(data.stars) || data.stars < 1 || data.stars > 5
          || !['private','public'].includes(data.visibility) || !key || key.length < 16 || key.length > 128
          || (data.body != null && (typeof data.body !== 'string' || data.body.length > 1000)))
          return error(400,'VALIDATION_ERROR','대표 메뉴, 사진 한 장과 별점 1~5점을 확인해 주세요.');
        const photoId = data.foodUploadId.toLowerCase();
        const proof = await photoProof(request,env,photoId,error);
        if (proof instanceof Response) return proof;
        rpc = 'food_diary_save_review';
        payload = {visit_input:data.visitId,menu_input:data.menuId,photo_input:photoId,...proof,
          stars_input:data.stars,body_input:data.body ?? null,visibility_input:data.visibility,key_input:key};
        if (data.tags?.length) {
          rpc='food_diary_save_tagged_review';
          Object.assign(payload,{tags_input:data.tags,pilot_input:!!pilot});
        }
        if (typed) {
          rpc='food_diary_save_custom_review';
          payload = {visit_input:data.visitId,name_input:data.menuName.trim(),photo_input:photoId,...proof,
            stars_input:data.stars,body_input:data.body ?? null,key_input:key,tags_input:data.tags ?? [],pilot_input:!!pilot};
        }
      }
      if (read) rpc = 'food_diary_visit';
      const signedPilot=pilot && (verify || saveReview || submitMenu || (expense && payload.proof_input));
      if(signedPilot && !['food_diary_save_tagged_review','food_diary_save_custom_review'].includes(rpc))rpc=rpc.replace('food_diary_','food_diary_pilot_');
      const call = () => fetch(new URL('/rest/v1/rpc/' + rpc, project.origin), {
        method:'POST', redirect:'manual',
        headers:{...(authorization ? {authorization} : {}),...(signedPilot?{'x-diary-pilot':env.DIARY_PILOT_TOKEN}:{}), apikey:env.SUPABASE_PUBLISHABLE_KEY, 'content-type':'application/json'},
        body:JSON.stringify(payload),
      });
      let response = await call();
      if (register && rpc === 'food_diary_register_store_at' && response.status === 404 && 'wrong_input' in payload) {
        // Before location-reports.sql is applied, keep the candidate without the flag.
        const {wrong_input, ...rest} = payload;
        payload = rest;
        response = await call();
      }
      if (register && rpc === 'food_diary_register_store_at' && response.status === 404) {
        // Before store-location-candidates.sql is applied, register without the candidate.
        rpc = 'food_diary_register_store';
        payload = {name_input:payload.name_input, address_input:payload.address_input};
        response = await call();
      }
      if ((capture || verify) && response.status===409)
        return error(409,'CAPTURE_CONFLICT','오늘 방문과 식당 위치 등록 여부를 확인해 주세요.');
      if ((capture || verify) && response.status===404)
        return error(404,'CAPTURE_NOT_FOUND','방문 또는 인증 사진을 확인할 수 없어요.');
      if (budget && response.status===409) return error(409,'STALE','다른 기기에서 예산을 변경했어요. 새로고침 후 다시 설정해 주세요.');
      if (budget && response.status===400) return error(400,'VALIDATION_ERROR','예산과 적용 월을 확인해 주세요.');
      if (favorites && response.status===409) return error(409,'HAS_DETAILS','개인 기록이 있어요. 즐겨찾기에서 확인 후 해제해 주세요.');
      if (favoriteDetails && response.status===409) return error(409,'STALE','즐겨찾기가 변경됐어요. 새로고침 후 다시 확인해 주세요.');
      if (favorites && response.status===404) return error(503,'SYNC_PENDING','즐겨찾기는 현재 이 기기에만 저장돼요.');
      if (changeVisit && response.status===409) return error(409,'STALE','다른 곳에서 수정했어요. 다시 불러와 주세요.');
      if (changeVisit && response.status===423) return error(423,'LINKED','연결된 기록이 있어 삭제하거나 식당을 변경할 수 없어요.');
      if (changeVisit && response.status===404) return error(404,'NOT_FOUND','방문 기록을 찾을 수 없어요. 목록을 새로고침해 주세요.');
      if (mapStores && response.status === 404)
        return error(503,'MAP_STORES_PENDING','주변 식당 검색을 준비하고 있어요.');
      if (search && !authorization && response.status === 404)
        return error(503,'GUEST_SEARCH_PENDING','지금은 공개 리뷰에서만 식당을 검색할 수 있어요.');
      if(withdraw && response.status===403) return error(403,'REAUTH_REQUIRED','같은 계정으로 5분 안에 다시 인증해 주세요.');
      if (response.status === 401 || response.status === 403) return error(response.status, 'UNAUTHORIZED', '접근 권한을 확인해 주세요.');
      if ((submitStore || decideStore) && [404,409].includes(response.status))
        return error(response.status,'STORE_CONFLICT','중복되거나 이미 변경된 정보입니다. 식당과 신청 내역을 다시 확인해 주세요.');
      if ((location || decideRevisit) && [404,409].includes(response.status))
        return error(response.status,'REVIEW_CHANGED','정보가 바뀌었거나 심사할 수 없습니다. 다시 불러와 주세요.');
      if (response.status===410) return error(410,'STORE_RETIRED','이전·병합·폐업 처리된 식당입니다. 식당을 다시 검색해 주세요.');
      if (storeAction && response.status===409) return error(409,'STORE_CONFLICT','이미 처리됐거나 같은 주소에 등록된 식당이 있어요. 다시 검색해 주세요.');
      if (storeAction && response.status===404) return error(404,'NOT_FOUND','식당을 찾을 수 없어요.');
      if (expense && response.status===409) return error(409,'EXPENSE_CONFLICT','방문 정보가 변경됐거나 이미 사용한 영수증입니다. 다시 불러와 주세요.');
      if (expense && response.status===404) return error(404,'NOT_FOUND','방문 기록을 찾을 수 없어요.');
      if ((decideMenu || submitMenu) && response.status===404) return error(404,'NOT_FOUND','식당 또는 제안을 찾을 수 없어요.');
      if (decideMenu && response.status===409) return error(409,'MENU_CLOSED','이미 처리된 제안입니다.');
      if (submitMenu && response.status===409) return error(409,'MENU_CONFLICT','이미 제출한 메뉴 또는 사진을 확인해 주세요.');
      if (ranking && response.status===404) return error(404,'NOT_FOUND','지역을 찾을 수 없어요.');
      if (ranking && response.status===400) return error(400,'VALIDATION_ERROR','기간을 확인해 주세요.');
      if (response.status === 404 && (saveReview || changeReview))
        return error(404,'NOT_FOUND','방문 또는 리뷰를 찾을 수 없어요.');
      if (response.status===423) return error(423,'RESTRICTED','커뮤니티 이용 제한 중입니다. 내 이용 내역을 확인해 주세요.');
      if ((appeal || resolveAppeal) && response.status===409) return error(409,'APPEAL_CONFLICT','이미 접수되었거나 처리된 이의 신청입니다.');
      if ((appeal || resolveAppeal) && response.status===404) return error(404,'NOT_FOUND','해당 내역을 찾을 수 없어요.');
      if (moderate && response.status===409)
        return error(409,'STALE_REPORT','이미 처리됐거나 상태가 변경됐어요. 목록을 새로고침해 주세요.');
      if (moderate && response.status===404) return error(404,'NOT_FOUND','신고를 찾을 수 없어요.');
      if (changeReview && response.status===424)
        return error(409,'MENU_PENDING','메뉴 승인 전에는 비공개로만 남길 수 있어요. 메뉴가 승인되면 공개로 바꿀 수 있어요.');
      if (locationReports && response.status===404) return error(503,'LOCATION_REPORTS_PENDING','위치 알림 목록을 준비하고 있어요.');
      if (pendingCounts && response.status===404) return error(503,'COUNTS_PENDING','대기 건수를 준비하고 있어요.');
      if(changeReview && response.status===409)return error(409,'REVIEW_CHANGED','다른 곳에서 변경된 리뷰예요. 최신 내용을 확인해 주세요.');
      if (response.status === 409 && saveReview)
        return error(409,'REVIEW_CONFLICT','이미 사용한 사진 또는 요청입니다. 저장된 리뷰를 확인해 주세요.');
      if (response.status === 409 && rpc === 'food_diary_vote_menu')
        return error(409, 'VOTE_CLOSED', '이미 처리된 제안이에요. 메뉴를 다시 열어 주세요.');
      if (response.status === 409) return error(409, 'IDEMPOTENCY_CONFLICT', '다른 요청에서 사용한 키입니다.');
      if (social && response.status===404) return error(404,'NOT_FOUND','더 이상 접근할 수 없어요.');
      if (block && response.status === 404) return error(404,'NOT_FOUND','회원을 찾을 수 없어요.');
      if ((publicRead || block || social || adminList || moderate || appeal || resolveAppeal) && response.status === 400) return error(400,'VALIDATION_ERROR','요청 내용을 확인해 주세요.');
      if (profile && response.status === 400) return error(400,'VALIDATION_ERROR','프로필 입력값을 확인해 주세요.');
      if (response.status === 400) return error(400, 'VALIDATION_ERROR', '방문 입력값을 확인해 주세요.');
      if (!response.ok) throw Error();
      if (block || reaction) return new Response(null,{status:204});
      const visit = await response.json();
      if (expense) {
        // Retry unconfirmed erasures on later edits. Retired IDs cannot be reattached.
        const keys=(visit.retired ?? []).filter(key=>/^receipt\/[a-f0-9-]{36}\/[a-f0-9-]{36}\.png$/.test(key));
        if (keys.length && env.FOOD_PHOTOS) {
          try {
            await env.FOOD_PHOTOS.delete(keys);
            await fetch(new URL('/rest/v1/rpc/food_diary_ack_receipts',project.origin),{
              method:'POST',redirect:'manual',
              headers:{authorization,apikey:env.SUPABASE_PUBLISHABLE_KEY,'content-type':'application/json'},
              body:JSON.stringify({ids_input:keys.map(key=>key.split('/')[2].slice(0,-4))}),
            });
          } catch { /* Access was already revoked in the database. */ }
        }
        return Response.json(visit.visit,{headers:{'cache-control':'private, no-store'}});
      }
      if (publicRead) {
        const visible = visit.items.filter(r => r.visibility === 'public' && uuid.test(r.id));
        const item = visible[0];
        if (detail && (!item || item.id !== detail[1].toLowerCase()))
          return error(404,'NOT_FOUND','공개 리뷰를 찾을 수 없어요.');
        const headers = {'cache-control':'private, no-store'};
        if (detail?.[2]) {
          if (!env.FOOD_PHOTOS) return error(503,'PHOTO_DISABLED','사진 저장소 연결을 준비 중입니다.');
          if (!uuid.test(item.memberId) || !uuid.test(item.foodUploadId)) throw Error();
          const file = await env.FOOD_PHOTOS.get('food/'+item.memberId+'/'+item.foodUploadId+'.png');
          if (!file) return error(404,'NOT_FOUND','사진을 찾을 수 없어요.');
          return new Response(file.body,{headers:{...headers,'content-type':'image/png','x-content-type-options':'nosniff'}});
        }
        return Response.json(detail ? publicReview(item,request) : {
          items:visible.map(r=>publicReview(r,request)),nextCursor:visit.nextCursor,
        },{headers});
      }
      if (profile && visit?.needsNickname === true)
        return error(404,'PROFILE_REQUIRED','닉네임을 설정해 주세요.');
      if ((location || storeDetail) && !visit) return error(404,'NOT_FOUND','영업 중인 식당을 찾을 수 없어요.');
      if (!visit) return error(404, 'NOT_FOUND', '방문 기록을 찾을 수 없습니다.');
      return Response.json(visit, {status:withdraw || submitStore || submitMenu || report || appeal ? 202 : capture || create || saveReview || (commentId && !listComments) ? 201 : 200, headers:{'cache-control':'private, no-store'}});
    } catch {
      return error(503, 'PROVIDER_UNAVAILABLE', 'Supabase 연결 또는 DB 설정을 확인해 주세요.');
    }
  },
};
