export const apiBase = '/v1';

export class ApiError extends Error {
  constructor(status, code, message, field) {
    super(message);
    Object.assign(this, {status, code, field});
  }
}

export const notFound = () => new ApiError(404, 'NOT_FOUND', '기록을 찾을 수 없습니다.');
export const invalid = field => new ApiError(400, 'VALIDATION_ERROR', '입력값을 확인해 주세요.', field);
export const uuidPattern = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
export const uuid = value => typeof value === 'string' && uuidPattern.test(value);
export const integer = (value, min, max) => Number.isInteger(value) && value >= min && value <= max;
export const text = value => typeof value === 'string' && !value.includes('\0') && value.isWellFormed();
export const date = value => {
  if (typeof value !== 'string' || !/^(?!0000)\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(value);
  return Number.isFinite(+parsed) && parsed.toISOString().slice(0, 10) === value;
};
export const imageTypes = ['image/jpeg', 'image/png', 'image/webp'];
export const amount = value => value === null || integer(value, 0, 2147483647);
export const reviewFields = {
  foodUploadId: uuid,
  stars: value => integer(value, 1, 5),
  visibility: value => ['private', 'public'].includes(value),
  body: value => text(value) && [...value].length <= 1000,
  tags: value => Array.isArray(value) && value.every(text) && new Set(value).size === value.length,
};

export async function readFields(request, fields, required = []) {
  const body = await request.json().catch(() => null);
  if (!body || typeof body !== 'object' || Array.isArray(body)) throw invalid('body');
  for (const field of required) {
    if (!Object.hasOwn(body, field)) throw invalid(field);
  }
  const result = {};
  for (const [field, check] of Object.entries(fields)) {
    if (!Object.hasOwn(body, field)) continue;
    if (!check(body[field])) throw invalid(field);
    result[field] = check === uuid ? body[field].toLowerCase() : body[field];
  }
  for (const field of Object.keys(body)) {
    if (!Object.hasOwn(fields, field)) throw invalid(field);
  }
  return result;
}

const koreaDate = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Asia/Seoul', year: 'numeric', month: '2-digit', day: '2-digit',
});
export const koreanDay = now => koreaDate.format(now);

export async function sha256(bytes) {
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
}
