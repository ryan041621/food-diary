import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { menus, storeId } from './local-db.mjs';

const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const monthPattern = /^\d{4}-(0[1-9]|1[0-2])$/;
const signatures = {
  'image/jpeg': bytes => bytes.subarray(0, 3).equals(Buffer.from([255, 216, 255])),
  'image/png': bytes => bytes.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex')),
  'image/webp': bytes => bytes.toString('ascii', 0, 4) === 'RIFF' && bytes.toString('ascii', 8, 12) === 'WEBP',
};

class ApiError extends Error {
  constructor(status, code, message, field) {
    super(message);
    Object.assign(this, { status, code, field });
  }
}
const invalid = field => new ApiError(400, 'VALIDATION_ERROR', '입력값을 확인해 주세요.', field);
const missing = () => new ApiError(404, 'NOT_FOUND', '기록을 찾을 수 없습니다.');
const conflict = (code, message) => new ApiError(409, code, message);

async function readBody(request, maxBytes) {
  const chunks = [];
  let size = 0;
  const reader = request.body?.getReader();
  if (!reader) return Buffer.alloc(0);
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) return Buffer.concat(chunks, size);
      size += value.byteLength;
      if (size > maxBytes) {
        await reader.cancel();
        throw invalid('body');
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
}

const isUuid = value => typeof value === 'string' && uuid.test(value);
const isDate = value => typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)
  && !value.startsWith('0000') && Number.isFinite(Date.parse(value))
  && new Date(value).toISOString().startsWith(value + 'T');

const fields = {
  uploads: {
    kind: value => value === 'food',
    contentType: value => typeof value === 'string' && Object.hasOwn(signatures, value),
    byteLength: value => Number.isInteger(value) && value >= 1 && value <= 10 * 1024 * 1024,
  },
  visits: {
    storeId: isUuid,
    recordedDate: isDate,
    paidKrw: value => value === null || Number.isInteger(value) && value >= 0 && value <= 2147483647,
  },
  reviews: {
    visitId: isUuid,
    menuId: isUuid,
    foodUploadId: isUuid,
    stars: value => Number.isInteger(value) && value >= 1 && value <= 5,
    visibility: value => value === 'private' || value === 'public',
    body: value => typeof value === 'string' && [...value].length <= 1000 && !value.includes('\0'),
    tags: value => Array.isArray(value) && value.every(tag => typeof tag === 'string' && !tag.includes('\0'))
      && new Set(value).size === value.length,
  },
};
const defaults = { uploads: {}, visits: { paidKrw: null }, reviews: { body: null, tags: [] } };

async function parseSubmission(request, resource) {
  let input;
  try {
    input = JSON.parse(await readBody(request, 64 * 1024));
  } catch {
    throw invalid('body');
  }
  if (input === null || typeof input !== 'object' || Array.isArray(input)) throw invalid('body');
  for (const name of Object.keys(input)) {
    if (!Object.hasOwn(fields[resource], name)) throw invalid(name);
  }
  for (const [name, validate] of Object.entries(fields[resource])) {
    if (!Object.hasOwn(input, name) && Object.hasOwn(defaults[resource], name)) continue;
    if (!validate(input[name])) throw invalid(name);
    if (name.endsWith('Id')) input[name] = input[name].toLowerCase();
  }
  return { ...defaults[resource], ...input };
}

const first = async (db, sql, params) => (await db.query(sql, params)).rows[0];

async function createOnce(db, memberId, resource, key, input, create) {
  return db.transaction(async tx => {
    const payload = JSON.stringify(input);
    const params = [memberId, resource, key, payload];
    await tx.query(`insert into local_requests (member_id, path, key, payload)
      values ($1, $2, $3, $4) on conflict do nothing`, params);
    const request = await first(tx, `select result, payload = $4::jsonb as matches from local_requests
      where member_id = $1 and path = $2 and key = $3 for update`, params);
    if (!request.matches) throw conflict('IDEMPOTENCY_CONFLICT', '이미 다른 내용에 사용한 요청 키입니다.');
    if (request.result !== null) return request.result;
    const result = await create(tx, memberId, input);
    await tx.query(`update local_requests set result = $4 where member_id = $1 and path = $2 and key = $3`,
      [memberId, resource, key, JSON.stringify(result)]);
    return result;
  });
}

const visitFields = 'id, store_id as "storeId", recorded_date::text as "recordedDate", verification, paid_krw as "paidKrw"';
const create = {
  async uploads(tx, memberId, input) {
    return first(tx, `insert into local_uploads (member_id, content_type, byte_length)
      values ($1, $2, $3) returning id, expires_at as "expiresAt", content_type as "contentType"`,
    [memberId, input.contentType, input.byteLength]);
  },
  async visits(tx, memberId, input) {
    if (!await first(tx, 'select id from stores where id = $1', [input.storeId])) throw invalid('storeId');
    return first(tx, `insert into visits (member_id, store_id, recorded_date, activity_date, paid_krw)
      values ($1, $2, $3, (now() at time zone 'Asia/Seoul')::date, $4) returning ${visitFields}`,
    [memberId, input.storeId, input.recordedDate, input.paidKrw]);
  },
  async reviews(tx, memberId, input) {
    const visit = await first(tx, 'select store_id from visits where id = $1 and member_id = $2 for update',
      [input.visitId, memberId]);
    if (!visit) throw missing();
    if (!await first(tx, 'select id from menus where id = $1 and store_id = $2', [input.menuId, visit.store_id])) {
      throw new ApiError(422, 'VISIT_MISMATCH', '방문한 식당의 메뉴를 선택해 주세요.', 'menuId');
    }
    const photo = await first(tx, 'select id from food_assets where id = $1 and member_id = $2', [input.foodUploadId, memberId]);
    if (!photo) throw new ApiError(422, 'UPLOAD_NOT_READY', '음식 사진 업로드를 완료해 주세요.', 'foodUploadId');
    const review = await first(tx, `insert into reviews (member_id, store_id, visit_id, menu_id, food_asset_id, stars, visibility, body, tags)
      values ($1, $2, $3, $4, $5, $6, $7, $8, array(select jsonb_array_elements_text($9::jsonb)))
      on conflict (food_asset_id) do nothing returning id`,
    [memberId, visit.store_id, input.visitId, input.menuId, photo.id, input.stars, input.visibility, input.body, JSON.stringify(input.tags)]);
    if (!review) throw conflict('PHOTO_DUPLICATE', '이미 기록에 사용한 사진입니다.');
    const xp = await first(tx, 'select granted, status from award_visit_xp($1, $2)', [input.visitId, memberId]);
    return { reviewId: review.id, grantedXp: xp.granted, xpStatus: xp.status };
  },
};

async function getUpload(db, id, memberId, lock = false) {
  const upload = await first(db, `select id, status, byte_length, content_type, content, expires_at <= now() as expired
    from local_uploads where id = $1 and member_id = $2 ${lock ? 'for update' : ''}`, [id, memberId]);
  if (!upload) throw missing();
  return upload;
}

async function writeContent(db, request, memberId, id) {
  const upload = await getUpload(db, id, memberId);
  if (upload.expired || upload.status !== 'pending') throw conflict('UPLOAD_CLOSED', '이 업로드는 종료되었습니다.');
  if (request.headers.get('content-type') !== upload.content_type) throw invalid('contentType');
  const content = await readBody(request, upload.byte_length);
  if (content.length !== upload.byte_length || !signatures[upload.content_type](content)) throw invalid('photo');
  const { affectedRows } = await db.query(`update local_uploads set content = $3
    where id = $1 and member_id = $2 and status = 'pending' and expires_at > now()`, [id, memberId, content]);
  if (!affectedRows) throw conflict('UPLOAD_CLOSED', '이 업로드는 종료되었습니다.');
  return new Response(null, { status: 204 });
}

async function completeUpload(db, memberId, id) {
  return db.transaction(async tx => {
    const upload = await getUpload(tx, id, memberId, true);
    if (upload.status === 'ready') return { id, status: 'ready' };
    if (upload.expired || !upload.content) throw conflict('UPLOAD_NOT_READY', '음식 사진을 먼저 업로드해 주세요.');
    const hash = createHash('sha256').update(upload.content).digest('hex');
    const asset = await first(tx, `insert into food_assets (id, member_id, storage_key, sha256)
      values ($1, $2, $3, $4) on conflict (sha256) do nothing returning id`, [id, memberId, 'local/' + id, hash]);
    if (!asset) throw conflict('PHOTO_DUPLICATE', '이미 등록한 사진입니다.');
    await tx.query("update local_uploads set status = 'ready' where id = $1", [id]);
    return { id, status: 'ready' };
  });
}

async function diary(db, memberId, month, origin) {
  if (!monthPattern.test(month) || month.startsWith('0000')) throw invalid('month');
  return db.transaction(async tx => {
    const range = [memberId, month + '-01'];
    const { rows: visits } = await tx.query(`select ${visitFields} from visits v
      where member_id = $1 and recorded_date >= $2::date and recorded_date < $2::date + interval '1 month'
      and exists (select 1 from reviews r where r.visit_id = v.id and r.deleted_at is null)
      order by recorded_date desc, id`, range);
    const { rows: reviews } = await tx.query(`select r.id, r.visit_id, r.store_id as "storeId", r.menu_id as "menuId",
      r.food_asset_id, r.stars, r.visibility, r.body, r.tags
      from reviews r join visits v on v.id = r.visit_id where r.member_id = $1
      and r.deleted_at is null and v.recorded_date >= $2::date and v.recorded_date < $2::date + interval '1 month'
      order by r.created_at desc, r.id`, range);
    const totals = await first(tx, `select paid_krw::float8 as "totalPaidKrw", visits_with_amount::int as "visitsWithAmount"
      from monthly_spend where member_id = $1 and month_start = $2`, range);
    const grouped = new Map(visits.map(visit => [visit.id, { visit, reviews: [] }]));
    for (const { visit_id, food_asset_id, body, ...review } of reviews) {
      if (body !== null) review.body = body;
      review.photoUrl = new URL('/v1/local/photos/' + food_asset_id, origin).href;
      grouped.get(visit_id).reviews.push(review);
    }
    return { month, visits: [...grouped.values()], ...(totals ?? { totalPaidKrw: null, visitsWithAmount: 0 }) };
  });
}

const json = (value, status = 200) => Response.json(value, { status, headers: { 'cache-control': 'no-store' } });
const prototypeUrl = new URL('../prototype.html', import.meta.url);
const demoUrl = new URL('./local-demo.js', import.meta.url);

export function localService(db) {
  return async request => {
    const url = new URL(request.url);
    const [, , resource, id, action] = url.pathname.split('/');
    const memberId = request.headers.get('x-member-id');
    const method = request.method;
    try {
      if (url.pathname === '/' || url.pathname === '/prototype.html') {
        const html = await readFile(prototypeUrl, 'utf8');
        return new Response(html.replace('<script>', '<script src="/local-demo.js"></script>\n<script>'),
          { headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' } });
      }
      if (url.pathname === '/local-demo.js') {
        const data = JSON.stringify({ storeId, menus: Object.fromEntries(menus.map(([id, label]) => [label, id])) });
        const script = 'window.foodDiaryCatalog = ' + data + ';\n' + await readFile(demoUrl, 'utf8');
        return new Response(script, { headers: { 'content-type': 'text/javascript; charset=utf-8', 'cache-control': 'no-store' } });
      }
      if (!memberId) throw missing();
      if (method === 'POST' && !id && Object.hasOwn(create, resource)) {
        const key = request.headers.get('idempotency-key');
        if (!key || key.length < 16 || key.length > 128 || /[^!-~]/.test(key)) throw invalid('Idempotency-Key');
        const input = await parseSubmission(request, resource);
        const result = await createOnce(db, memberId, resource, key, input, create[resource]);
        if (resource !== 'uploads') return json(result, 201);
        return json({
          id: result.id, expiresAt: result.expiresAt, headers: { 'content-type': result.contentType },
          url: new URL('/v1/uploads/' + result.id + '/content', url).href,
        }, 201);
      }
      if (resource === 'uploads' && isUuid(id)) {
        if (method === 'PUT' && action === 'content') return await writeContent(db, request, memberId, id);
        if (method === 'PUT' && action === 'completion') return json(await completeUpload(db, memberId, id), 202);
        if (method === 'GET' && !action) {
          const { status, expired } = await getUpload(db, id, memberId);
          return json({ id, status: expired && status === 'pending' ? 'rejected' : status });
        }
      }
      if (method === 'GET' && url.pathname === '/v1/me/diary') {
        return json(await diary(db, memberId, url.searchParams.get('month') ?? '', url));
      }
      if (method === 'GET' && resource === 'local' && id === 'photos' && isUuid(action)) {
        const photo = await first(db, `select u.content, u.content_type from local_uploads u
          where u.id = $1 and u.member_id = $2 and u.status = 'ready'
          and exists (select 1 from reviews r where r.food_asset_id = u.id and r.deleted_at is null)`, [action, memberId]);
        if (!photo) throw missing();
        return new Response(photo.content, { headers: {
          'content-type': photo.content_type, 'cache-control': 'private, no-store', 'x-content-type-options': 'nosniff',
        } });
      }
      throw missing();
    } catch (error) {
      const requestId = request.headers.get('x-request-id');
      if (error instanceof ApiError) return json({ code: error.code, message: error.message, requestId, field: error.field }, error.status);
      // Database exceptions may contain bound values and private photo paths.
      console.error('Local Worker request failed', requestId);
      return json({ code: 'INTERNAL_ERROR', message: '기록 처리 중 오류가 발생했습니다.', requestId }, 500);
    }
  };
}
