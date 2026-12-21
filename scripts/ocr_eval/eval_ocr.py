"""무료 OCR 엔진 3종으로 합성 메뉴판을 읽고 메뉴명·가격 인식률을 잰다.
사용: python eval_ocr.py tesseract|easyocr|rapidocr  (OCR_WORK 폴더의 syn/·real/ 이미지)"""
import json, re, sys, time, subprocess, glob, os
WORK = os.environ.get('OCR_WORK', '/tmp/ocr')
truth = json.load(open(os.path.join(WORK, 'syn', 'truth.json')))
ENG = sys.argv[1]

def lev(a, b):
  p = list(range(len(b)+1))
  for i, x in enumerate(a, 1):
    c = [i]
    for j, y in enumerate(b, 1): c.append(min(p[j]+1, c[j-1]+1, p[j-1]+(x != y)))
    p = c
  return p[-1]

norm = lambda s: re.sub(r'[\s.·…:_\-~]+', '', s)
PRICE = re.compile(r'(\d{1,3}(?:[,.]\d{3})+|\d{4,6})\s*원?$')

import math
def quad(t, b):
  (x0, y0), (x1, y1), _, (x3, y3) = [tuple(map(float, p)) for p in b]
  cx = sum(float(p[0]) for p in b)/4; cy = sum(float(p[1]) for p in b)/4
  return (t, cx, cy, math.hypot(x3-x0, y3-y0), math.atan2(y1-y0, x1-x0) if x1-x0 > 20 else None)

# 엔진별로 [(text, cx, cy, h)] 줄 조각을 돌려준다
def run_tesseract(path):
  out = subprocess.run(['tesseract', path, '-', '-l', 'kor+eng', '--psm', '6', 'tsv'], capture_output=True, text=True).stdout
  rows = {}
  for ln in out.splitlines()[1:]:
    f = ln.split('\t')
    if len(f) < 12 or not f[11].strip() or float(f[10]) < 0: continue
    k = (f[2], f[3], f[4])
    x, y, w, h = map(int, f[6:10])
    rows.setdefault(k, []).append((x, f[11], y+h/2, h))
  return [(' '.join(t for _, t, _, _ in sorted(v)), 0, sum(c for *_, c, _ in v)/len(v), max(hh for *_, hh in v), None) for v in rows.values()]

if ENG == 'rapidocr':
  from rapidocr import RapidOCR, LangRec, OCRVersion, LangDet
  from rapidocr import ModelType
  ocr = RapidOCR(params={'Det.ocr_version': OCRVersion.PPOCRV5, 'Det.model_type': ModelType.MOBILE, 'Rec.lang_type': LangRec.KOREAN, 'Rec.ocr_version': OCRVersion.PPOCRV5, 'Rec.model_type': ModelType.MOBILE, 'Global.use_cls': False})
  def run(path):
    r = ocr(path); res = []
    if r.boxes is None: return res
    return [quad(t, b) for b, t in zip(r.boxes, r.txts)]
elif ENG == 'easyocr':
  import easyocr
  rd = easyocr.Reader(['ko', 'en'], gpu=False, verbose=False)
  def run(path):
    return [quad(t, b) for b, t, _ in rd.readtext(path)]
else:
  run = run_tesseract

def to_lines(frags):
  # 같은 높이(y)의 조각을 한 줄로 묶는다: 메뉴명과 가격이 따로 잡혀도 한 행으로 맞추기 위함
  # 사진이 기울면 같은 행의 메뉴명(왼쪽)과 가격(오른쪽) 높이가 달라지므로 글자 상자 기울기의 중앙값으로 보정
  angs = sorted(f[4] for f in frags if f[4] is not None)
  tan = math.tan(angs[len(angs)//2]) if angs else 0
  frags = sorted([(t, x, y - tan*x, h) for t, x, y, h, _ in frags], key=lambda f: f[2]); lines = []
  for t, x, y, h in frags:
    if lines and abs(lines[-1][0] - y) < max(h, 10)*0.6: lines[-1][1].append((x, t))
    else: lines.append([y, [(x, t)]])
  return [' '.join(t for _, t in sorted(p)) for _, p in lines]

def parse(lines):
  items = []
  for l in lines:
    l = l.strip(); m = PRICE.search(l)
    if not m: continue
    name = re.sub(r'[.·…:_\-~\s]+$', '', l[:m.start()]).strip()
    price = re.sub(r'[.,]', '', m.group(1))
    items.append((name, price))
  return items

res = {}
files = sorted(glob.glob(os.path.join(WORK, 'syn', '*.png'))) + sorted(glob.glob(os.path.join(WORK, 'real', '*.jpg')))
for path in files:
  key = os.path.basename(path)[:-4]; tr = truth.get(key)
  t0 = time.time(); lines = to_lines(run(path)); dt = time.time()-t0
  if not tr: res[key] = {'lines': lines, 'sec': dt}; continue
  got = parse(lines)
  name_cer = price_ok = pair_ok = name_ok = 0
  for n, p in tr['items']:
    p = p.replace(',', '')
    best = min(got, key=lambda g: lev(norm(g[0]), norm(n)), default=('', ''))
    e = lev(norm(best[0]), norm(n)) / len(norm(n))
    name_cer += min(e, 1); name_ok += e == 0
    price_ok += any(g[1] == p for g in got)
    pair_ok += e == 0 and best[1] == p
  k = len(tr['items'])
  title_ok = any(norm(tr['title']) in norm(l) for l in lines)
  res[key] = {'style': tr['style'], 'level': tr['level'], 'cer': name_cer/k, 'name': name_ok/k, 'price': price_ok/k,
              'pair': pair_ok/k, 'title': title_ok, 'extra': max(0, len(got)-k), 'sec': dt, 'lines': lines}
  print(key, f"name={name_ok}/{k} price={price_ok}/{k} pair={pair_ok}/{k} {dt:.2f}s", flush=True)
json.dump(res, open(os.path.join(WORK, f'res_{ENG}.json'), 'w'), ensure_ascii=False, indent=1)
