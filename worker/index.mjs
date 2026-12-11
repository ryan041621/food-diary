import {identify, unauthorized} from './auth.mjs';
import {database, one} from './database.mjs';
import {completeUpload, reserveUpload, stageUpload, uploadStatus} from './uploads.mjs';
import {catalog, createReview, createVisit, deleteReview, diary, getPhoto, getReview,
  patchReview, progress} from './records.mjs';
import {ApiError, apiBase, invalid, notFound, uuid} from './validation.mjs';

const headers = {'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff'};
const json = (body, status = 200) => Response.json(body, {status, headers});
const empty = () => new Response(null, {status: 204, headers});
async function route(tx, request, url, member, now, env) {
  const {method} = request;
  const path = url.pathname.slice(apiBase.length);
  const [, resource, id, child] = path.split('/');
  if (method === 'GET' && path === '/search/naver') {
    throw new ApiError(503, 'PROVIDER_UNAVAILABLE', '네이버 지역 검색은 현재 연결되지 않았습니다.');
  }
  if (method === 'GET' && path === '/search') {
    const query = url.searchParams.get('q');
    if (query === null) throw invalid('q');
    const needle = query.trim().toLowerCase();
    const {stores, menus} = await catalog(tx);
    const matches = value => value.toLowerCase().includes(needle);
    const storeIds = new Set(stores.filter(store => matches(store.name) || matches(store.address)).map(store => store.id));
    const matchedMenus = menus.filter(menu => matches(menu.name) || storeIds.has(menu.storeId));
    for (const menu of matchedMenus) storeIds.add(menu.storeId);
    return json({stores: stores.filter(store => storeIds.has(store.id)), menus: matchedMenus, reviewers: []});
  }
  if (method === 'GET' && resource === 'stores' && uuid(id) && path === `/stores/${id}`) {
    const {stores, menus} = await catalog(tx);
    const store = stores.find(item => item.id === id.toLowerCase());
    if (!store) throw notFound();
    return json({store, menus: menus.filter(menu => menu.storeId === store.id)});
  }
  if (method === 'GET' && resource === 'reviews' && uuid(id)) {
    if (path === `/reviews/${id}`) return json(await getReview(tx, id, member, url));
    if (path === `/reviews/${id}/photo`) {
      return new Response(await getPhoto(tx, id, member), {headers: {...headers, 'Content-Type': 'image/png'}});
    }
  }

  if (!member) throw unauthorized();
  if (method === 'GET' && path === '/me') {
    const profile = await one(tx, 'select id, nickname from members where id=$1', [member]);
    if (!profile) throw unauthorized();
    return json(profile);
  }
  if (method === 'GET' && path === '/me/progress') return json(await progress(tx, member, now));
  if (method === 'GET' && path === '/me/diary') return json(await diary(tx, url, member));
  if (method === 'POST' && path === '/visits') return json(await createVisit(tx, request, url, member, now), 201);
  if (method === 'POST' && path === '/reviews') return json(await createReview(tx, request, url, member), 201);
  if (method === 'POST' && path === '/uploads') return json(await reserveUpload(tx, request, url, member, now), 201);

  if (resource === 'uploads' && uuid(id)) {
    if (method === 'GET' && path === `/uploads/${id}`) return json(await uploadStatus(tx, id, member, now));
    if (method === 'PUT' && child === 'completion' && path === `/uploads/${id}/completion`) {
      return json(await completeUpload(tx, id, member, now, env.IMAGES), 202);
    }
  }
  const localUpload = /^\/local\/uploads\/([^/]+)\/bytes$/.exec(path);
  if (method === 'PUT' && localUpload && uuid(localUpload[1])) {
    await stageUpload(tx, request, localUpload[1], member, now);
    return empty();
  }
  if (resource === 'reviews' && uuid(id) && path === `/reviews/${id}`) {
    if (method === 'PATCH') return json(await patchReview(tx, request, id, member, url));
    if (method === 'DELETE') {
      await deleteReview(tx, id, member);
      return empty();
    }
  }
  throw notFound();
}

export default {
  async fetch(request, env) {
    const requestId = crypto.randomUUID();
    try {
      const url = new URL(request.url);
      if (!url.pathname.startsWith(`${apiBase}/`)) throw notFound();
      const member = await identify(request, env);
      const now = env.CLOCK ? new Date(await (await env.CLOCK.fetch('https://clock.internal/')).text()) : new Date();
      const db = database(env.DATABASE_URL);
      return await db.transaction(tx => route(tx, request, url, member, now, env));
    } catch (error) {
      if (error instanceof ApiError) {
        return json({code: error.code, message: error.message, requestId,
          ...(error.field ? {field: error.field} : {})}, error.status);
      }
      console.error('Food Diary request failed', requestId, error.code ?? error.name);
      return json({code: 'INTERNAL_ERROR', message: '잠시 후 다시 시도해 주세요.', requestId}, 500);
    }
  },
};
