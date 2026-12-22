export function naverEnabled(env) {
  return env.NAVER_SEARCH_ENABLED==='true' && !!env.NAVER_CLIENT_ID?.trim()
    && !!env.NAVER_CLIENT_SECRET?.trim() && /^[0-9a-f]{64}$/.test(env.NAVER_BUDGET_KEY??'');
}

export async function searchNaver(request,env,error) {
  const unavailable=()=>error(503,'PROVIDER_UNAVAILABLE','네이버 검색을 사용할 수 없어요. 등록된 식당을 검색해 주세요.');
  const limited=()=>error(429,'RATE_LIMITED','네이버 검색 한도에 도달했어요. 등록된 식당을 검색해 주세요.');
  if (!naverEnabled(env)) return unavailable();
  const terms=new URL(request.url).searchParams.getAll('q');
  const query=terms[0]?.trim();
  if (terms.length!==1 || !query || query.length>120 || /[\x00-\x1f]/.test(query))
    return error(400,'VALIDATION_ERROR','검색어를 확인해 주세요.');
  try {
    const project=new URL(env.SUPABASE_URL);
    if(project.protocol!=='https:' || !env.SUPABASE_PUBLISHABLE_KEY) return unavailable();
    const reserve=await fetch(new URL('/rest/v1/rpc/food_diary_reserve_naver',project.origin),{
      method:'POST',redirect:'manual',signal:AbortSignal.timeout(3000),
      headers:{apikey:env.SUPABASE_PUBLISHABLE_KEY,'content-type':'application/json'},
      body:JSON.stringify({proof:env.NAVER_BUDGET_KEY}),
    });
    if (!reserve.ok) return unavailable();
    const state=await reserve.json();
    if (state==='limited') return limited();
    if (state!=='reserved') return unavailable();
    const url=new URL('https://naverapihub.apigw.ntruss.com/search/v1/local');
    url.search=new URLSearchParams({query,display:'5',start:'1',sort:'random'});
    const response=await fetch(url,{redirect:'manual',signal:AbortSignal.timeout(4000),cache:'no-store',
      headers:{'X-NCP-APIGW-API-KEY-ID':env.NAVER_CLIENT_ID.trim(),'X-NCP-APIGW-API-KEY':env.NAVER_CLIENT_SECRET.trim()}});
    if(response.status===429) return limited();
    if(!response.ok) return unavailable();
    const {items}=await response.json();
    const required=['title','link','category','address','mapx','mapy'];
    const allowed=[...required,'description','telephone','roadAddress'];
    if(!Array.isArray(items) || items.length>5 || items.some(row=>required.some(k=>typeof row?.[k]!=='string')))
      return unavailable();
    return Response.json({source:'naver_search',items:items.map(row=>Object.fromEntries(
      allowed.filter(k=>typeof row[k]==='string').map(k=>[k,row[k]])))},
      {headers:{'cache-control':'private, no-store'}});
  } catch { return unavailable(); }
}
