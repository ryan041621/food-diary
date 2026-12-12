"""Package the Flutter web build and visit API for a single Worker upload."""
from pathlib import Path
import shutil,gzip,json,mimetypes
root = Path(__file__).resolve().parents[1]
out = root / '.wrangler' / 'hosted-ui'
out.mkdir(parents=True, exist_ok=True)
web=root/'app/build/web'
assert '"useLocalCanvasKit":true' not in (web/'flutter_bootstrap.js').read_text()
shutil.copyfile(root/'worker/supabase.mjs',out/'api.mjs')
shutil.copyfile(root/'worker/naver.mjs',out/'naver.mjs')
shutil.copyfile(root/'worker/photo-cleanup.mjs',out/'photo-cleanup.mjs')
shutil.copyfile(root/'worker/food-photos.mjs',out/'food-photos.mjs')
shutil.copyfile(root/'worker/visit-check.html',out/'visit-check.html')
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
(out/'wrangler.json').write_text(json.dumps(dict(name='food-diary-visits',main='index.mjs',compatibility_date='2026-07-30',keep_vars=True,rules=[dict(type='Data',globs=['**/*.bin'],fallthrough=True)])))
