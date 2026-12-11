import {ApiError, uuid} from './validation.mjs';

export const unauthorized = () => new ApiError(401, 'UNAUTHENTICATED', '로그인이 필요합니다.');
const unavailable = () => new ApiError(503, 'PROVIDER_UNAVAILABLE', '로그인 서비스에 연결할 수 없습니다.');

export async function identify(request, env, fetchUser = fetch) {
  const authorization = request.headers.get('Authorization');
  const local = env.FOOD_DIARY_LOCAL_FIXTURES === 'true';
  const {SUPABASE_URL: project, SUPABASE_PUBLISHABLE_KEY: key} = env;
  const hosted = Boolean(project || key);
  let endpoint;

  if (hosted) {
    try {
      const url = new URL(project);
      if (url.protocol !== 'https:' || url.username || url.password || !key) throw unavailable();
      endpoint = new URL('/auth/v1/user', url.origin);
    } catch {
      throw unavailable();
    }
  } else if (!local || !env.AUTH) {
    throw unavailable();
  }

  if (!authorization) return null;
  if (!/^Bearer [^\s]+$/i.test(authorization)) throw unauthorized();

  let response;
  try {
    response = hosted
      ? await fetchUser(endpoint, {
        headers: {Authorization: authorization, apikey: key}, redirect: 'error',
      })
      : await env.AUTH.fetch('https://auth.internal/member', {headers: {Authorization: authorization}});
  } catch {
    throw unavailable();
  }
  if (response.status === 401 || response.status === 403) throw unauthorized();
  if (!response.ok) throw unavailable();
  const user = await response.json().catch(() => null);
  const memberId = hosted ? user?.id : user?.memberId;
  if (!uuid(memberId)) throw unauthorized();
  return memberId.toLowerCase();
}
