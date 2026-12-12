// The app converts still photos to non-interlaced 8-bit RGB/RGBA before upload.
const signature = Uint8Array.of(137,80,78,71,13,10,26,10);
const maxBytes = 5 * 1024 * 1024;
const crcTable = Uint32Array.from({length:256}, (_, n) => {
  for (let i=0; i<8; i++) n = (n >>> 1) ^ ((n & 1) ? 0xedb88320 : 0);
  return n;
});
function crc(bytes) {
  let value = -1;
  for (const b of bytes) value = (value >>> 8) ^ crcTable[(value ^ b) & 255];
  return (value ^ -1) >>> 0;
}
function chunk(name, data) {
  const bytes = new Uint8Array(12 + data.length);
  const view = new DataView(bytes.buffer);
  view.setUint32(0, data.length);
  bytes.set(new TextEncoder().encode(name), 4);
  bytes.set(data, 8);
  view.setUint32(8 + data.length, crc(bytes.subarray(4, -4)));
  return bytes;
}
async function bounded(stream, limit) {
  const bytes = new Uint8Array(limit);
  let used = 0;
  for await (const part of stream) {
    if (used + part.length > limit) throw Error();
    bytes.set(part, used);
    used += part.length;
  }
  return bytes.subarray(0, used);
}

export async function sanitizePhoto(stream) {
  const file = await bounded(stream, maxBytes);
  if (!signature.every((b,i) => file[i] === b)) throw Error();
  const view = new DataView(file.buffer, 0, file.length);
  let pos = 8;
  const blocks = [];
  let header;
  while (true) {
    const size = view.getUint32(pos);
    const end = pos + 8 + size;
    if (end + 4 > file.length || view.getUint32(end) !== crc(file.subarray(pos+4,end))) throw Error();
    const type = String.fromCharCode(...file.subarray(pos+4,pos+8));
    const data = file.subarray(pos+8,end);
    pos = end + 4;
    if (!header) {
      if (type !== 'IHDR' || size !== 13) throw Error();
      header = data;
    } else if (type === 'IDAT') {
      if (blocks.length >= 4096) throw Error();
      blocks.push(data);
    } else if (type === 'IEND') {
      if (size || pos !== file.length || !blocks.length) throw Error();
      break;
    } else if (!/^[a-z][A-Za-z]{3}$/.test(type) || ['acTL','fcTL','fdAT'].includes(type)) {
      throw Error();
    }
  }
  const width = view.getUint32(16), height = view.getUint32(20);
  if (!width || !height || width > 1024 || height > 1024 || header[8] !== 8 ||
      ![2,6].includes(header[9]) || header[10] || header[11] || header[12]) throw Error();
  const stride = 1 + width * (header[9] === 2 ? 3 : 4);
  const rows = await bounded(new Blob(blocks).stream().pipeThrough(new DecompressionStream('deflate')), stride * height);
  if (rows.length !== stride * height) throw Error();
  for (let i=0; i<rows.length; i+=stride) if (rows[i] > 4) throw Error();
  // Rebuild with only structural chunks. Never copy camera metadata or extra compressed bytes.
  const compressed = await bounded(new Blob([rows]).stream().pipeThrough(new CompressionStream('deflate')), maxBytes);
  return new Blob([signature,chunk('IHDR',header),chunk('IDAT',compressed),chunk('IEND',new Uint8Array())]).arrayBuffer();
}

async function photoLocation(request, env, id, error, kind) {
  if (!env.FOOD_PHOTOS) return error(503,'PHOTO_DISABLED','사진 저장소 연결을 준비 중입니다.');
  const project = new URL(env.SUPABASE_URL);
  if (project.protocol !== 'https:') throw Error();
  const reading = request.method === 'GET';
  const path = reading ? '/rest/v1/rpc/food_diary_'+({store:'evidence',menu:'board',food:'photo',receipt:'receipt'}[kind])+'_owner' : '/auth/v1/user';
  const session = await fetch(new URL(path,project.origin), {
    method:reading ? 'POST' : 'GET', redirect:'manual',
    headers:{authorization:request.headers.get('authorization'),apikey:env.SUPABASE_PUBLISHABLE_KEY,
      'content-type':'application/json'},
    body:reading ? JSON.stringify({photo_input:id}) : undefined,
  });
  if ([401,403].includes(session.status)) return error(401,'UNAUTHORIZED','다시 로그인해 주세요.');
  if (!session.ok) throw Error();
  const data = await session.json();
  const owner = reading ? data : data.id;
  if (reading && !owner) return error(404,'NOT_FOUND','사진을 찾을 수 없어요.');
  if (typeof owner !== 'string' || !/^[a-f0-9-]{36}$/i.test(owner)) throw Error();
  if (!reading) {
    const check=await fetch(new URL('/rest/v1/rpc/food_diary_upload_actor',project.origin),{
      method:'POST',redirect:'manual',headers:{authorization:request.headers.get('authorization'),
        apikey:env.SUPABASE_PUBLISHABLE_KEY,'content-type':'application/json'},body:'{}',
    });
    if(!check.ok || (await check.json()).id!==owner) return error(401,'UNAUTHORIZED','계정 상태를 확인해 주세요.');
  }
  const key = kind + '/' + owner + '/' + id + '.png';
  return {owner,key};
}

export async function photoProof(request, env, id, error, capture=false, kind='food') {
  if (!/^[a-f0-9]{64}$/.test(env.PHOTO_SIGNING_KEY ?? ''))
    return error(503,'PHOTO_DISABLED','사진 저장소 연결을 준비 중입니다.');
  const location = await photoLocation(request,env,id,error,kind);
  if (location instanceof Response) return location;
  const photo = await env.FOOD_PHOTOS.head(location.key);
  const hash = photo?.customMetadata?.sha256;
  if (!hash) return error(422,'UPLOAD_NOT_READY','사진을 먼저 저장해 주세요.');
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey('raw',encoder.encode(env.PHOTO_SIGNING_KEY),
    {name:'HMAC',hash:'SHA-256'},false,['sign']);
  const parts = capture ? ['capture',location.owner,id,photo.uploaded.getTime()] : [location.owner,id,hash];
  if (kind!=='food') parts.unshift(kind);
  const proof = await crypto.subtle.sign('HMAC',key,encoder.encode(parts.join(':')));
  const hex = Array.from(new Uint8Array(proof),b=>b.toString(16).padStart(2,'0')).join('');
  return capture ? {uploaded_input:photo.uploaded.getTime(),signature_input:hex} : {hash_input:hash,proof_input:hex};
}

export async function privatePhoto(request, env, id, error, kind='food') {
  const location = await photoLocation(request,env,id,error,kind);
  if (location instanceof Response) return location;
  const {key} = location;
  const headers = {'cache-control':'private, no-store'};
  if (request.method === 'GET') {
    const photo = await env.FOOD_PHOTOS.get(key);
    if (!photo) return error(404,'NOT_FOUND','사진을 찾을 수 없어요.');
    return new Response(photo.body,{headers:{...headers,'content-type':'image/png','x-content-type-options':'nosniff'}});
  }
  let bytes;
  try {
    if (request.headers.get('content-type') !== 'image/png') throw Error();
    bytes = await sanitizePhoto(request.body);
  } catch {
    return error(400,'PHOTO_INVALID','다른 사진을 선택해 주세요.');
  }
  const hash = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),
    b=>b.toString(16).padStart(2,'0')).join('');
  const result = await env.FOOD_PHOTOS.put(key,bytes,{
    onlyIf:{etagDoesNotMatch:'*'}, customMetadata:{sha256:hash}, httpMetadata:{contentType:'image/png'},
  });
  if (!result && (await env.FOOD_PHOTOS.head(key))?.customMetadata?.sha256 !== hash)
    return error(409,'UPLOAD_CLOSED','이미 저장된 사진은 교체할 수 없어요.');
  return Response.json({id,status:'ready'},{headers,status:result ? 201 : 200});
}
