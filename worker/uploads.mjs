import {Buffer} from 'node:buffer';
import {one, replay} from './database.mjs';
import {ApiError, apiBase, imageTypes, integer, invalid, notFound, readFields, sha256} from './validation.mjs';

const uploadFields = {
  kind: value => value === 'food',
  contentType: value => imageTypes.includes(value),
  byteLength: value => integer(value, 1, 10485760),
};
const expired = (upload, now) => +upload.expires_at <= +now;
const notReady = () => new ApiError(409, 'UPLOAD_NOT_READY', '사진 업로드를 완료해 주세요.');
export const duplicatePhoto = () => new ApiError(409, 'PHOTO_DUPLICATE', '이미 사용된 음식 사진입니다.');

export async function reserveUpload(tx, request, url, member, now) {
  const input = await readFields(request, uploadFields, Object.keys(uploadFields));
  return replay(tx, request, member, url.pathname, input, async () => {
    const expiresAt = new Date(+now + 15 * 60 * 1000).toISOString();
    const {id} = await one(tx, `
      insert into food_uploads (member_id, content_type, byte_length, expires_at)
      values ($1,$2,$3,$4) returning id
    `, [member, input.contentType, input.byteLength, expiresAt]);
    return {id, expiresAt, url: new URL(`${apiBase}/local/uploads/${id}/bytes`, url).href,
      headers: {'Content-Type': input.contentType}};
  });
}

async function ownedUpload(tx, id, member) {
  const upload = await one(tx, `
    select id, asset_id, consumed_at, content_type, byte_length, staged_bytes, expires_at
    from food_uploads where id=$1 and member_id=$2 for update
  `, [id, member]);
  if (!upload) throw notFound();
  return upload;
}

async function readBytes(request, length) {
  if (request.headers.has('Content-Length') && Number(request.headers.get('Content-Length')) !== length) {
    throw invalid('byteLength');
  }
  const bytes = Buffer.alloc(length);
  const reader = request.body?.getReader();
  if (!reader) throw invalid('byteLength');
  let position = 0;
  for (;;) {
    const {done, value} = await reader.read();
    if (done) break;
    if (position + value.length > length) {
      await reader.cancel();
      throw invalid('byteLength');
    }
    bytes.set(value, position);
    position += value.length;
  }
  if (position !== length) throw invalid('byteLength');
  return bytes;
}

export async function stageUpload(tx, request, id, member, now) {
  const upload = await ownedUpload(tx, id, member);
  if (expired(upload, now) || upload.asset_id) throw notReady();
  if (request.headers.get('Content-Type') !== upload.content_type) throw invalid('contentType');
  const bytes = await readBytes(request, upload.byte_length);
  await tx.query('update food_uploads set staged_bytes=$2 where id=$1', [id, bytes]);
}

export async function uploadStatus(tx, id, member, now) {
  const upload = await ownedUpload(tx, id, member);
  return {id, status: upload.asset_id ? 'ready' : expired(upload, now) ? 'rejected' : 'pending'};
}

export async function completeUpload(tx, id, member, now, images) {
  const upload = await ownedUpload(tx, id, member);
  if (upload.asset_id) return {id, status: 'ready'};
  if (expired(upload, now) || !upload.staged_bytes) throw notReady();

  const image = await images.fetch('https://images.internal/normalize', {
    method: 'POST', headers: {'Content-Type': upload.content_type}, body: upload.staged_bytes,
  });
  if (image.status === 422) throw new ApiError(422, 'VALIDATION_ERROR', '음식 사진 형식을 확인해 주세요.', 'photo');
  if (!image.ok) throw new ApiError(503, 'PROVIDER_UNAVAILABLE', '사진을 다시 처리해 주세요.');
  const bytes = Buffer.from(await image.arrayBuffer());
  const asset = await one(tx, `
    insert into food_assets (member_id, storage_key, sha256) values ($1,$2,$3)
    on conflict (sha256) do nothing returning id
  `, [member, `local/food/${id}`, await sha256(bytes)]);
  if (!asset) throw duplicatePhoto();
  await tx.query(`
    update food_uploads set staged_bytes=null, final_bytes=$2, asset_id=$3 where id=$1
  `, [id, bytes, asset.id]);
  return {id, status: 'ready'};
}

export async function consumeUpload(tx, id, member) {
  const upload = await ownedUpload(tx, id, member);
  if (!upload.asset_id) throw notReady();
  if (upload.consumed_at) throw duplicatePhoto();
  await tx.query('update food_uploads set consumed_at=now() where id=$1', [id]);
  return upload.asset_id;
}
