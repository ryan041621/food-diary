// 행정안전부 일반음식점 인허가 정보(공공데이터포털, 이용허락범위 제한 없음)를 조회한다.
// 네이버·카카오 결과와 달리 상호·주소·좌표를 등록 양식에 채우고 저장할 수 있다.
// 근거: docs/naver-search-terms.md#다른-지도데이터-출처-비교-2026-12-21-추가-조사
const endpoint = 'https://apis.data.go.kr/1741000/general_restaurants/info';

export const publicRestaurantsEnabled = env => /^[0-9A-Za-z%+/=]{20,200}$/.test(env.DATA_GO_KR_KEY ?? '');

// EPSG:5174(Korea Modified Central Belt, Bessel) → WGS84.
// PROJ의 "Korean 1985 to WGS 84 (1)" Molodensky-Badekas 변환과 같은 상수를 쓴다.
const BESSEL = {a: 6377397.155, f: 1 / 299.1528128};
const WGS84 = {a: 6378137, f: 1 / 298.257223563};
const rad = Math.PI / 180;
const LAT0 = 38 * rad, LON0 = 127.002890277778 * rad, X0 = 200000, Y0 = 500000;
const MB = {dx: -145.907, dy: 505.034, dz: 685.756, rx: -1.162, ry: 2.347, rz: 1.592, s: 6.342,
  px: -3159521.31, py: 4068151.32, pz: 3748113.85};

function meridian(phi, e2) {
  const e4 = e2 * e2, e6 = e4 * e2;
  return (1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi
    - (3 * e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * Math.sin(2 * phi)
    + (15 * e4 / 256 + 45 * e6 / 1024) * Math.sin(4 * phi)
    - (35 * e6 / 3072) * Math.sin(6 * phi);
}

function inverseTm(x, y) {
  const {a, f} = BESSEL, e2 = f * (2 - f), ep2 = e2 / (1 - e2);
  const m = meridian(LAT0, e2) * a + (y - Y0);
  const mu = m / (a * (1 - e2 / 4 - 3 * e2 * e2 / 64 - 5 * e2 ** 3 / 256));
  const e1 = (1 - Math.sqrt(1 - e2)) / (1 + Math.sqrt(1 - e2));
  const phi1 = mu + (3 * e1 / 2 - 27 * e1 ** 3 / 32) * Math.sin(2 * mu)
    + (21 * e1 ** 2 / 16 - 55 * e1 ** 4 / 32) * Math.sin(4 * mu)
    + (151 * e1 ** 3 / 96) * Math.sin(6 * mu) + (1097 * e1 ** 4 / 512) * Math.sin(8 * mu);
  const s = Math.sin(phi1), c = Math.cos(phi1), t = Math.tan(phi1);
  const n1 = a / Math.sqrt(1 - e2 * s * s), r1 = a * (1 - e2) / (1 - e2 * s * s) ** 1.5;
  const c1 = ep2 * c * c, t1 = t * t, d = (x - X0) / n1;
  const lat = phi1 - (n1 * t / r1) * (d * d / 2 - (5 + 3 * t1 + 10 * c1 - 4 * c1 * c1 - 9 * ep2) * d ** 4 / 24
    + (61 + 90 * t1 + 298 * c1 + 45 * t1 * t1 - 252 * ep2 - 3 * c1 * c1) * d ** 6 / 720);
  const lon = LON0 + (d - (1 + 2 * t1 + c1) * d ** 3 / 6
    + (5 - 2 * c1 + 28 * t1 - 3 * c1 * c1 + 8 * ep2 + 24 * t1 * t1) * d ** 5 / 120) / c;
  return [lat, lon];
}

function toCartesian([lat, lon], {a, f}) {
  const e2 = f * (2 - f), n = a / Math.sqrt(1 - e2 * Math.sin(lat) ** 2);
  return [n * Math.cos(lat) * Math.cos(lon), n * Math.cos(lat) * Math.sin(lon), n * (1 - e2) * Math.sin(lat)];
}

function toGeodetic([x, y, z], {a, f}) {
  const e2 = f * (2 - f), p = Math.hypot(x, y);
  let lat = Math.atan2(z, p * (1 - e2));
  for (let i = 0; i < 6; i++) {
    const n = a / Math.sqrt(1 - e2 * Math.sin(lat) ** 2);
    lat = Math.atan2(z + e2 * n * Math.sin(lat), p);
  }
  return [lat / rad, Math.atan2(y, x) / rad];
}

export function tm5174ToWgs84(x, y) {
  const [bx, by, bz] = toCartesian(inverseTm(x, y), BESSEL);
  const sec = rad / 3600, rx = MB.rx * sec, ry = MB.ry * sec, rz = MB.rz * sec, k = 1 + MB.s * 1e-6;
  const ux = bx - MB.px, uy = by - MB.py, uz = bz - MB.pz;
  // coordinate frame rotation convention
  const out = [
    MB.dx + MB.px + k * (ux + rz * uy - ry * uz),
    MB.dy + MB.py + k * (-rz * ux + uy + rx * uz),
    MB.dz + MB.pz + k * (ry * ux - rx * uy + uz),
  ];
  const [lat, lng] = toGeodetic(out, WGS84);
  return {lat: Math.round(lat * 1e6) / 1e6, lng: Math.round(lng * 1e6) / 1e6};
}

// WGS84 → EPSG:5174. 위의 역변환을 고정점 반복으로 되돌린다(근처 범위 검색에만 쓰므로 1m 이내면 충분).
export function wgs84ToTm5174(lat, lng) {
  let x = 200000 + (lng - 127.00289) * 111320 * Math.cos(lat * rad), y = 500000 + (lat - 38) * 110950;
  for (let i = 0; i < 6; i++) {
    const back = tm5174ToWgs84(x, y);
    x += (lng - back.lng) * 111320 * Math.cos(lat * rad);
    y += (lat - back.lat) * 110950;
  }
  return {x, y};
}

const text = value => typeof value === 'string' ? value.trim() : '';

export function publicRestaurant(row) {
  const name = text(row?.BPLC_NM), roadAddress = text(row?.ROAD_NM_ADDR), lotAddress = text(row?.LOTNO_ADDR);
  if (!name || !(roadAddress || lotAddress)) return null;
  const x = Number.parseFloat(row.CRD_INFO_X), y = Number.parseFloat(row.CRD_INFO_Y);
  const point = Number.isFinite(x) && Number.isFinite(y) && x > 0 && x < 600000 && y > -200000 && y < 1000000
    ? tm5174ToWgs84(x, y) : null;
  const inKorea = point && point.lat > 32 && point.lat < 39.5 && point.lng > 124 && point.lng < 132.5;
  return {name: name.slice(0, 120), roadAddress: roadAddress.slice(0, 240), lotAddress: lotAddress.slice(0, 240),
    category: text(row.SNTTN_BZSTAT_NM).slice(0, 40), permitDate: /^\d{4}-\d{2}-\d{2}$/.test(row.LCPMT_YMD ?? '') ? row.LCPMT_YMD : null,
    lat: inKorea ? point.lat : null, lng: inKorea ? point.lng : null};
}

export async function searchPublicRestaurants(request, env, error) {
  const unavailable = () => error(503, 'PROVIDER_UNAVAILABLE', '공공데이터 식당 검색을 사용할 수 없어요. 직접 입력해 주세요.');
  const authorization = request.headers.get('authorization');
  if (!/^Bearer \S+$/i.test(authorization ?? '')) return error(401, 'UNAUTHORIZED', '로그인이 필요합니다.');
  if (!publicRestaurantsEnabled(env)) return unavailable();
  const params = new URL(request.url).searchParams;
  const terms = params.getAll('q'), areas = params.getAll('area');
  const query = terms[0]?.trim(), area = areas[0]?.trim() ?? '';
  const invalid = value => /[\x00-\x1f%_]/.test(value);
  if (terms.length !== 1 || areas.length > 1 || !query || query.length < 2 || query.length > 60 || invalid(query)
    || area.length > 40 || invalid(area))
    return error(400, 'VALIDATION_ERROR', '식당 이름은 2–60자, 동네는 40자 이내로 입력해 주세요.');
  // UI-073: 앱이 약 1km 단위로 뭉갠 위치(소수 둘째 자리)를 보내면 그 근처만 찾는다. 위치는 저장하지 않는다.
  const lats = params.getAll('lat'), lngs = params.getAll('lng');
  let near = null;
  if (lats.length || lngs.length) {
    const lat = Number(lats[0]), lng = Number(lngs[0]);
    if (lats.length !== 1 || lngs.length !== 1 || !/^\d{2,3}\.\d{1,2}$/.test(lats[0]) || !/^\d{2,3}\.\d{1,2}$/.test(lngs[0])
      || lat < 33 || lat > 39 || lng < 124 || lng > 132)
      return error(400, 'VALIDATION_ERROR', '위치를 다시 확인해 주세요.');
    near = wgs84ToTm5174(lat, lng);
  }
  try {
    const project = new URL(env.SUPABASE_URL);
    if (project.protocol !== 'https:' || !env.SUPABASE_PUBLISHABLE_KEY) return unavailable();
    // 공공데이터 일일 호출량을 회원만 쓰도록 세션을 확인한다.
    const user = await fetch(new URL('/auth/v1/user', project.origin), {redirect: 'manual', signal: AbortSignal.timeout(3000),
      headers: {apikey: env.SUPABASE_PUBLISHABLE_KEY, authorization}});
    if (user.status === 401 || user.status === 403) return error(401, 'UNAUTHORIZED', '로그인이 필요합니다.');
    if (!user.ok) return unavailable();
    // 공공데이터포털은 가끔 연결을 끊는다. 시간 안에서 한 번 더 시도한다.
    const deadline = Date.now() + 10000;
    const fetchRows = async (name, rows, half = 0) => {
      const url = new URL(endpoint);
      const box = near && half ? {'cond[CRD_INFO_X::GTE]': String(Math.round(near.x - half)), 'cond[CRD_INFO_X::LTE]': String(Math.round(near.x + half)),
        'cond[CRD_INFO_Y::GTE]': String(Math.round(near.y - half)), 'cond[CRD_INFO_Y::LTE]': String(Math.round(near.y + half))} : {};
      url.search = new URLSearchParams({serviceKey: env.DATA_GO_KR_KEY, pageNo: '1', numOfRows: String(rows), returnType: 'json',
        'cond[BPLC_NM::LIKE]': name, 'cond[SALS_STTS_CD::EQ]': '01', ...(area ? {'cond[ROAD_NM_ADDR::LIKE]': area} : {}), ...box});
      for (let attempt = 0; attempt < 2; attempt++) {
        const left = deadline - Date.now();
        if (left < 1000) break;
        try {
          const response = await fetch(url, {redirect: 'manual', signal: AbortSignal.timeout(Math.min(4500, left)), cache: 'no-store'});
          if (response.status >= 400 && response.status < 500) return null;
          if (!response.ok) continue;
          const body = (await response.json())?.response?.body;
          const found = body?.items?.item ?? [];
          if (!body || typeof found !== 'object') return null;
          return {total: body.totalCount, rows: Array.isArray(found) ? found : [found]};
        } catch { /* 다음 시도 */ }
      }
      return null;
    };
    // 근처(가로세로 약 5km) → 없으면 넓게(약 20km) → 없으면 전국. 가까운 순 정렬과 거리는 앱이 계산한다.
    let result = null, scope = 'nationwide';
    if (near) {
      for (const [half, name] of [[2500, 'near'], [10000, 'wide']]) {
        result = await fetchRows(query, 100, half);
        if (!result) return unavailable();
        if (result.rows.length) { scope = name; break; }
      }
    }
    if (!result?.rows.length) result = await fetchRows(query, 10);
    if (!result) return unavailable();
    // 상호의 띄어쓰기가 달라 못 찾으면(예: ‘어쩌다마주친한’ ↔ ‘어쩌다 마주친 한식당’) 글자 사이를 비워 다시 찾고,
    // 띄어쓰기를 뺀 상호에 검색어가 그대로 들어 있는 곳만 남긴다.
    const compact = value => value.replace(/\s+/g, '');
    const letters = [...compact(query)];
    if (!result.rows.length && letters.length >= 2) {
      const loose = await fetchRows(letters.join('%'), 30);
      if (loose) {
        const rows = loose.rows.filter(row => compact(text(row?.BPLC_NM)).includes(letters.join('')));
        result = {total: rows.length, rows};
      }
    }
    const items = result.rows.map(publicRestaurant).filter(Boolean).slice(0, scope === 'nationwide' ? 10 : 100);
    const body = {totalCount: result.total};
    return Response.json({source: 'mois_general_restaurants', attribution: '행정안전부 일반음식점 인허가 정보(공공데이터포털)',
      total: Number.isInteger(body.totalCount) ? body.totalCount : items.length, ...(near ? {scope} : {}), items},
    {headers: {'cache-control': 'private, no-store'}});
  } catch { return unavailable(); }
}
