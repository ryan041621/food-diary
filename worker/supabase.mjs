import { privatePhoto } from './food-photos.mjs';
import checkPage from './visit-check.html';

// PostgREST verifies the user's bearer token. Both RPCs scope access with auth.uid().
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    if (request.method === 'GET' && path === '/visit-check') {
      return new Response(checkPage, {headers:{
        'content-type':'text/html; charset=utf-8', 'cache-control':'no-store',
        'content-security-policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self' " + new URL(env.SUPABASE_URL).origin + "; form-action 'none'; frame-ancestors 'none'; base-uri 'none'",
      }});
    }
    if (request.method === 'GET' && path === '/visit-check/config') {
      if (!env.SUPABASE_PUBLISHABLE_KEY?.startsWith('sb_publishable_')) return new Response(null, {status:503});
      return Response.json({project:new URL(env.SUPABASE_URL).origin, key:env.SUPABASE_PUBLISHABLE_KEY});
    }
    const menuRoute = /^\/v1\/stores\/([^/]+)\/menus(\/votes)?$/.exec(path);
    const menus = menuRoute && uuid.test(menuRoute[1]) && (request.method === 'POST' || (!menuRoute[2] && request.method === 'GET'));
    const register = request.method === 'POST' && path === '/v1/stores';
    const search = request.method === 'GET' && path === '/v1/search';
    const list = request.method === 'GET' && path === '/v1/visits';
    const create = request.method === 'POST' && path === '/v1/visits';
    const id = path.split('/').at(-1);
    const read = request.method === 'GET' && path === '/v1/visits/' + id && uuid.test(id);
    const requestId = crypto.randomUUID();
    const error = (status, code, message) => Response.json({code, message, requestId}, {status});
    const photo = ['GET','PUT'].includes(request.method) && path === '/v1/food-photos/' + id && uuid.test(id);
    if (!photo && !menus && !register && !create && !search && !list && !read) return error(404, 'NOT_FOUND', '경로를 확인해 주세요.');
    const authorization = request.headers.get('authorization');
    if (!/^Bearer \S+$/i.test(authorization ?? '')) return error(401, 'UNAUTHORIZED', '로그인이 필요합니다.');
    if (photo) {
      try { return await privatePhoto(request,env,id.toLowerCase(),error); }
      catch { return error(503,'PHOTO_UNAVAILABLE','사진 저장소에 연결할 수 없어요.'); }
    }
    let payload = list ? {} : {visit_id: id};
    let rpc;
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
    }
    if (search) {
      rpc = 'food_diary_search_stores';
      const query = new URL(request.url).searchParams.get('q') ?? '';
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
      if (read) rpc = 'food_diary_visit';
      const response = await fetch(new URL('/rest/v1/rpc/' + rpc, project.origin), {
        method:'POST', redirect:'manual',
        headers:{authorization, apikey:env.SUPABASE_PUBLISHABLE_KEY, 'content-type':'application/json'},
        body:JSON.stringify(payload),
      });
      if (response.status === 401 || response.status === 403) return error(response.status, 'UNAUTHORIZED', '접근 권한을 확인해 주세요.');
      if (response.status === 409 && rpc === 'food_diary_vote_menu')
        return error(409, 'VOTE_CLOSED', '이미 처리된 제안이에요. 메뉴를 다시 열어 주세요.');
      if (response.status === 409) return error(409, 'IDEMPOTENCY_CONFLICT', '다른 요청에서 사용한 키입니다.');
      if (response.status === 400) return error(400, 'VALIDATION_ERROR', '방문 입력값을 확인해 주세요.');
      if (!response.ok) throw Error();
      const visit = await response.json();
      if (!visit) return error(404, 'NOT_FOUND', '방문 기록을 찾을 수 없습니다.');
      return Response.json(visit, {status:create ? 201 : 200, headers:{'cache-control':'private, no-store'}});
    } catch {
      return error(503, 'PROVIDER_UNAVAILABLE', 'Supabase 연결 또는 DB 설정을 확인해 주세요.');
    }
  },
};
