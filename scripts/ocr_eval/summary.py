"""res_*.json을 양식별로 집계한다."""
import json, os
WORK = os.environ.get("OCR_WORK", "/tmp/ocr")
for e in ["tesseract", "easyocr", "rapidocr"]:
  if not os.path.exists(os.path.join(WORK, f"res_{e}.json")): continue
  r=json.load(open(os.path.join(WORK, f"res_{e}.json"))); by={}
  for k,v in r.items():
    if 'style' not in v: continue
    by.setdefault(v['style'],[]).append(v); by.setdefault('ALL',[]).append(v)
  print('==',e)
  for s,vs in by.items():
    n=len(vs); f=lambda k: sum(v[k] for v in vs)/n
    print(f"{s:12} name={f('name')*100:5.1f} cer={f('cer')*100:5.1f} price={f('price')*100:5.1f} pair={f('pair')*100:5.1f} title={sum(v['title'] for v in vs)}/{n} extra={sum(v['extra'] for v in vs)} sec={f('sec'):.2f}")
