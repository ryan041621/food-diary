const apiRoute = /^\/v1\/(uploads(?:\/[0-9a-f-]{36}(?:\/(?:content|completion))?)?|visits|reviews|me\/diary|local\/photos\/[0-9a-f-]{36})$/i;
const demoRoutes = new Set(['/', '/prototype.html', '/local-demo.js']);

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (!env.LOCAL_SERVICE || !env.LOCAL_MEMBERS) {
      return new Response('Local development bindings are required.', { status: 503 });
    }
    const requestId = crypto.randomUUID();
    const headers = new Headers(request.headers);
    headers.delete('x-member-id');
    headers.set('x-request-id', requestId);
    if (demoRoutes.has(url.pathname) && request.method === 'GET') {
      return env.LOCAL_SERVICE.fetch(new Request(request, { headers }));
    }
    if (!apiRoute.test(url.pathname)) {
      return Response.json({ code: 'NOT_FOUND', message: '경로를 찾을 수 없습니다.', requestId }, { status: 404 });
    }
    const token = /^Bearer (\S+)$/.exec(headers.get('authorization') ?? '')?.[1];
    if (!token || !Object.hasOwn(env.LOCAL_MEMBERS, token)) {
      return Response.json({ code: 'UNAUTHORIZED', message: '로컬 테스트 로그인이 필요합니다.', requestId }, { status: 401 });
    }
    headers.set('x-member-id', env.LOCAL_MEMBERS[token]);
    headers.delete('authorization');
    return env.LOCAL_SERVICE.fetch(new Request(request, { headers }));
  },
};
