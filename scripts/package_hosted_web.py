"""Package the Flutter web build and visit API for a single Worker upload."""
from pathlib import Path
import shutil,gzip,json,mimetypes,subprocess
root = Path(__file__).resolve().parents[1]
out = root / '.wrangler' / 'hosted-ui'
out.mkdir(parents=True, exist_ok=True)
web=root/'app/build/web'
assert '"useLocalCanvasKit":true' not in (web/'flutter_bootstrap.js').read_text()
shutil.copyfile(root/'worker/supabase.mjs',out/'api.mjs')
shutil.copyfile(root/'worker/naver.mjs',out/'naver.mjs')
shutil.copyfile(root/'worker/public-restaurants.mjs',out/'public-restaurants.mjs')
shutil.copyfile(root/'worker/photo-cleanup.mjs',out/'photo-cleanup.mjs')
shutil.copyfile(root/'worker/food-photos.mjs',out/'food-photos.mjs')
shutil.copyfile(root/'worker/visit-check.html',out/'visit-check.html')
# 메뉴판 글자 인식 실행기·모델(약 33MB)은 Worker 스크립트 한도(3MB)에 넣을 수 없어 정적 자산으로 올린다.
subprocess.run(['node','--use-env-proxy',str(root/'scripts/fetch_ocr_assets.mjs')],check=True)
shutil.rmtree(out/'assets',ignore_errors=True)
shutil.copytree(root/'.ocr-assets',out/'assets')
lines=["import api from './api.mjs';"]
rows=[]
for p in sorted(web.rglob('*')):
 if not p.is_file() or 'canvaskit' in p.relative_to(web).parts: continue
 path='/'+p.relative_to(web).as_posix()
 i=len(rows)
 (out/f'f{i}.bin').write_bytes(gzip.compress(p.read_bytes(),mtime=0))
 lines.append(f"import f{i} from './f{i}.bin';")
 rows.append(f"[{json.dumps(path)}, [f{i},{json.dumps(mimetypes.guess_type(path)[0] or 'application/octet-stream')}]]")
lines.append('const files=new Map(['+','.join(rows)+']);')
lines.append("""export default {scheduled:api.scheduled,async fetch(request,env){
 const path=new URL(request.url).pathname;
 const file=files.get(path==='/'?'/index.html':path);
 if(!file || !['GET','HEAD'].includes(request.method)) return api.fetch(request,env);
 const headers={'Content-Type':file[1],'Cache-Control':'no-cache'};
 const body=request.method==='HEAD'?null:new Blob([file[0]]).stream().pipeThrough(new DecompressionStream('gzip'));
 return new Response(body,{headers});
}};""")
(out/'index.mjs').write_text('\n'.join(lines))
(out/'wrangler.json').write_text(json.dumps(dict(name='food-diary-visits',main='index.mjs',compatibility_date='2026-07-30',keep_vars=True,assets=dict(directory='assets'),rules=[dict(type='Data',globs=['**/*.bin'],fallthrough=True)])))
