// Verify the actual compressed Worker package without contacting any providers.
import {Miniflare} from 'miniflare';
import {readFile,readdir} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import {MODELS,RUNTIME} from './fetch_ocr_assets.mjs';

const root=fileURLToPath(new URL('../',import.meta.url));
const web=join(root,'app/build/web');
const dir=join(root,'.wrangler/hosted-ui');
const hash=data=>createHash('sha256').update(data).digest('hex');
const modules=[];
for(const path of await readdir(dir)){
  const type=path.endsWith('.bin')?'Data':path.endsWith('.mjs')?'ESModule':path==='visit-check.html'?'Text':null;
  if(!type)continue;
  const contents=await readFile(join(dir,path),type==='Data'?null:'utf8');
  if(type!=='Data' && path!=='index.mjs'){
    const name=path==='api.mjs'?'supabase.mjs':path;
    assert.equal(hash(contents),hash(await readFile(join(root,'worker',name))),path+' is stale');
  }
  modules.push({path,type,contents});
}
modules.sort((a,b)=>Number(b.path==='index.mjs')-Number(a.path==='index.mjs'));
let outbound=0;
const worker=new Miniflare({
  modules,compatibilityDate:'2026-07-30',
  bindings:{SUPABASE_URL:'https://project.example',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_local'},
  outboundService:()=>{outbound++;return new Response(null,{status:503});}
});
const get=(path,method='GET')=>worker.dispatchFetch('https://local.example'+path,{method});
try{
  const paths=(await readdir(web,{recursive:true,withFileTypes:true}))
    .filter(entry=>entry.isFile()).map(entry=>join(entry.parentPath,entry.name).slice(web.length))
    .filter(path=>!path.startsWith('/canvaskit/'));
  for(const path of ['/index.html','/capture.js','/menu-ocr.js','/ocr/menu-ocr-worker.mjs','/ocr/menu-ocr-core.mjs','/ocr/korean_dict.txt','/naver-map.html','/flutter_bootstrap.js','/main.dart.js'])assert.ok(paths.includes(path),path);
  // 글자 인식 모델·실행기는 정적 자산으로 올라가야 한다(Worker 스크립트에 넣지 않음)
  assert.deepEqual(JSON.parse(await readFile(join(dir,'wrangler.json'),'utf8')).assets,{directory:'assets'});
  for(const model of MODELS) assert.equal(hash(await readFile(join(dir,'assets/ocr',model.file))),model.sha256,model.file);
  for(const name of RUNTIME) assert.ok((await readFile(join(dir,'assets/ocr/ort',name))).length>0,name);
  for(const path of ['/ocr/models/det.onnx','/ocr/ort/ort.wasm.min.mjs']) assert.ok(!paths.includes(path),path+' must stay out of the script');
  const fonts=await (await get('/assets/FontManifest.json')).json();
  const icons=fonts.find(font=>font.family==='MaterialIcons');
  assert.ok(icons?.fonts.some(font=>paths.includes('/assets/'+font.asset)), 'Missing MaterialIcons font');
  const hangul=fonts.find(font=>font.family==='DiaryHangul');
  assert.ok(hangul?.fonts.some(font=>paths.includes('/assets/'+font.asset)), 'Missing bundled Hangul font');
  assert.ok(paths.includes('/assets/assets/fonts/OFL.txt'), 'Missing Hangul font license');
  for(const path of paths){
    const response=await get(path);
    assert.equal(response.status,200,path);
    assert.equal(hash(Buffer.from(await response.arrayBuffer())),hash(await readFile(web+path)),path);
    if(/\.m?js$/.test(path)) assert.match(response.headers.get('content-type'),/javascript/);
  }
  assert.equal(await (await get('/?code=placeholder')).text(),await readFile(join(web,'index.html'),'utf8'));
  assert.equal((await (await get('/main.dart.js','HEAD')).arrayBuffer()).byteLength,0);
  const config=await (await get('/visit-check/config')).json();
  assert.equal(config.reviewsEnabled,false);
  assert.equal(config.naverEnabled,false);
  assert.deepEqual(config.providers,[]);
  assert.equal((await get('/v1/visits')).status,401);
  assert.equal((await get('/v1/search/naver?q=test')).status,503);
  assert.equal((await get('/not-a-file')).status,404);
  assert.equal(outbound,0);
  console.log('PASS · '+paths.length+' packaged files · OCR assets · callback · HEAD · configuration · access control · no external calls');
}finally{await worker.dispose();}
