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

// Compare horizontal gradients on a 9 x 8 luminance grid. Decode PNG row
// predictors before averaging. Never derive this signal for non-food uploads.
function paeth(a,b,c) {
  const da=Math.abs(b-c), db=Math.abs(a-c), dc=Math.abs(a+b-2*c);
  return da<=db && da<=dc?a:db<=dc?b:c;
}
// Normalize food uploads before computing their exact digest as well. A change
// of lossless PNG predictor or adding an opaque alpha channel is not a new meal.
function decodeFood(rows,width,height,channels){
  const stride=width*channels+1;
  const rgba=channels===4?rows:new Uint8Array((width*4+1)*height);
  for(let y=0;y<height;y++){
    const start=y*stride+1,filter=rows[start-1];
    rows[start-1]=0;
    if(filter) for(let c=start;c<start+stride-1;c++){
      const left=c>=start+channels?rows[c-channels]:0,up=y?rows[c-stride]:0;
      rows[c]+=filter===1?left:filter===2?up:filter===3?(left+up)>>>1:
        paeth(left,up,c>=start+channels&&y?rows[c-stride-channels]:0);
    }
    if(channels===3) for(let x=0;x<width;x++){
      const src=start+x*3,dst=y*(width*4+1)+1+x*4;
      rgba[dst]=rows[src];rgba[dst+1]=rows[src+1];rgba[dst+2]=rows[src+2];rgba[dst+3]=255;
    }
  }
  return rgba;
}
function foodPattern(pixels,width,height) {
  if(width<36 || height<32) return null;
  const sums=new Float64Array(72),counts=new Uint32Array(72);
  for(let y=0;y<height;y++){
    const start=y*(width*4+1)+1,group=Math.floor(y*8/height)*9;
    for(let x=0;x<width;x++){
      const pos=start+x*4;
      if(pixels[pos+3]!==255) return null;
      const cell=group+Math.floor(x*9/width);
      sums[cell]+=(77*pixels[pos]+150*pixels[pos+1]+29*pixels[pos+2])/256;
      counts[cell]++;
    }
  }
  for(let i=0;i<72;i++) sums[i]/=counts[i];
  let bits='',rising=0,falling=0;
  for(let i=0;i<72;i++) if(i%9!==8){
    const diff=sums[i+1]-sums[i];
    bits+=diff>0?'1':'0';
    if(diff>=8) rising++;
    if(diff<=-8) falling++;
  }
  // Low-detail images and simple gradients are too ambiguous.
  return rising>=12 && falling>=12 ? bits : null;
}

export async function sanitizePhoto(stream, metadata=null) {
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
  let rows = await bounded(new Blob(blocks).stream().pipeThrough(new DecompressionStream('deflate')), stride * height);
  if (rows.length !== stride * height) throw Error();
  for (let i=0; i<rows.length; i+=stride) if (rows[i] > 4) throw Error();
  if(metadata){
    rows=decodeFood(rows,width,height,header[9]===2?3:4);
    header[9]=6;
    const pattern=foodPattern(rows,width,height);
    if(pattern) metadata.pattern=pattern;
  }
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
  const pattern=kind==='food' && !capture && /^[01]{64}$/.test(photo.customMetadata.pattern??'')
    ? photo.customMetadata.pattern : null;
  if(pattern) parts.push(pattern);
  if (kind!=='food') parts.unshift(kind);
  const proof = await crypto.subtle.sign('HMAC',key,encoder.encode(parts.join(':')));
  const hex = Array.from(new Uint8Array(proof),b=>b.toString(16).padStart(2,'0')).join('');
  return capture ? {uploaded_input:photo.uploaded.getTime(),signature_input:hex} : {hash_input:hash,proof_input:pattern?pattern+':'+hex:hex};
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
  const metadata={};
  let bytes;
  try {
    if (request.headers.get('content-type') !== 'image/png') throw Error();
    bytes = await sanitizePhoto(request.body,kind==='food'?metadata:null);
  } catch {
    return error(400,'PHOTO_INVALID','다른 사진을 선택해 주세요.');
  }
  const hash = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),
    b=>b.toString(16).padStart(2,'0')).join('');
  const result = await env.FOOD_PHOTOS.put(key,bytes,{
    onlyIf:{etagDoesNotMatch:'*'}, customMetadata:{sha256:hash,...metadata}, httpMetadata:{contentType:'image/png'},
  });
  if (!result && (await env.FOOD_PHOTOS.head(key))?.customMetadata?.sha256 !== hash)
    return error(409,'UPLOAD_CLOSED','이미 저장된 사진은 교체할 수 없어요.');
  return Response.json({id,status:'ready'},{headers,status:result ? 201 : 200});
}

// Bounded trial on the existing project. Only the Worker can call the object
// RPC. The caller's bearer is forwarded unchanged for owner/withdrawal checks.
export function pilotStorage(env,request) {
  const token=env.DIARY_PILOT_TOKEN;
  if (env.FOOD_PHOTOS || !/^[a-f0-9]{64}$/.test(token??'')) return null;
  const project=new URL(env.SUPABASE_URL);
  if(project.protocol!=='https:') return null;
  const authorization=request.headers.get('authorization');
  async function rpc(op,path=null,image=null,pattern=null) {
    const res=await fetch(new URL('/rest/v1/rpc/food_diary_pilot_object',project.origin),{
      method:'POST',redirect:'manual',headers:{'content-type':'application/json',apikey:env.SUPABASE_PUBLISHABLE_KEY,
        'x-diary-pilot':token,...(op!=='ready' && authorization?{authorization}:{})},
      body:JSON.stringify({op,object_path:path,image_input:image,pattern_input:pattern}),
      signal:AbortSignal.timeout(op==='ready'?3500:20000),
    });
    if(!res.ok)throw Object.assign(Error('Photo service unavailable'),{status:res.status});
    return res.json();
  }
  return {
    async ready(){try{return (await rpc('ready'))?.ready===true;}catch{return false;}},
    async get(path){
      const value=await rpc('get',path);
      if(!value)return null;
      const raw=atob(value.image);
      const body=new Uint8Array(raw.length);
      for(let i=0;i<raw.length;i++)body[i]=raw.charCodeAt(i);
      return {body};
    },
    async head(path){
      const meta=await rpc('head',path);
      return meta?{customMetadata:meta}:null;
    },
    async put(path,bytes,options){
      if(bytes.byteLength>1600000)throw Object.assign(Error('Photo size'),{status:413});
      const data=new Uint8Array(bytes);
      let raw='';
      for(let i=0;i<data.length;i+=16384)raw+=String.fromCharCode(...data.subarray(i,i+16384));
      const result=await rpc('put',path,btoa(raw),options.customMetadata.pattern??null);
      return result.created?result:null;
    },
    // Receipt retirement already deletes the row atomically in Postgres.
    async delete(){},
  };
}
