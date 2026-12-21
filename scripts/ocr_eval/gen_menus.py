"""합성 메뉴판 이미지와 정답(JSON)을 만든다. 실제 사진 조건(원근, 흐림, 잡음, 조명, JPEG)을 흉내낸다."""
import json, random, os
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import numpy as np, cv2

WORK = os.environ.get('OCR_WORK', '/tmp/ocr')
random.seed(7); np.random.seed(7)
F = '/usr/share/fonts/truetype/nanum/'
FONTS = {
  'gothic': F+'NanumGothicBold.ttf', 'square': F+'NanumSquareB.ttf', 'myeongjo': F+'NanumMyeongjoBold.ttf',
  'barunpen': F+'NanumBarunpenB.ttf', 'pen': F+'NanumPen.ttf', 'brush': F+'NanumBrush.ttf',
  'noto': ('/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc', 1),
}
MENUS = [
  ('대륭식당', [('김치찌개','9,000'),('된장찌개','9,000'),('제육볶음','11,000'),('순두부찌개','9,500'),('공기밥','1,000')]),
  ('할머니국밥', [('돼지국밥','10,000'),('순대국밥','10,000'),('내장국밥','11,000'),('수육(소)','18,000'),('수육(대)','25,000'),('막걸리','5,000')]),
  ('을지면옥', [('물냉면','14,000'),('비빔냉면','14,000'),('회냉면','15,000'),('편육','25,000'),('만두(반접시)','8,000')]),
  ('분식천국', [('떡볶이','4,500'),('순대','5,000'),('튀김(5개)','4,000'),('김밥','3,500'),('라볶이','6,000'),('쫄면','7,000'),('어묵','1,000')]),
  ('삼겹살 명가', [('생삼겹살 1인분','16,000'),('목살 1인분','16,000'),('항정살 150g','18,000'),('된장찌개','3,000'),('냉면','6,000'),('소주','5,000')]),
  ('카페 온기', [('아메리카노','4,500'),('카페라떼','5,000'),('바닐라라떼','5,500'),('딸기스무디','6,500'),('얼그레이','5,000')]),
  ('중화반점', [('짜장면','7,000'),('짬뽕','8,500'),('탕수육(소)','18,000'),('볶음밥','8,000'),('깐풍기','28,000'),('군만두','6,000')]),
  ('엄마손 백반', [('오늘의 백반','9,000'),('고등어구이 정식','12,000'),('불고기 정식','12,000'),('비빔밥','9,000'),('계란말이','7,000')]),
]
STYLES = [  # 이름, 글꼴, 배경, 글자색, 열화 강도
  ('print_clean', 'gothic', (250,248,240), (20,20,20), 0),
  ('print_photo', 'square', (245,240,225), (30,25,20), 1),
  ('serif_photo', 'myeongjo', (238,230,210), (60,30,20), 1),
  ('chalkboard', 'barunpen', (35,45,40), (235,235,225), 1),
  ('handwritten', 'pen', (250,245,230), (20,30,90), 1),
  ('brush_hard', 'brush', (200,40,30), (255,245,200), 2),
  ('noto_hard', 'noto', (255,255,255), (0,0,0), 2),
]

def font(key, size):
  f = FONTS[key]
  return ImageFont.truetype(f[0], size, index=f[1]) if isinstance(f, tuple) else ImageFont.truetype(f, size)

def render(title, items, style):
  _, fk, bg, fg, _ = style
  W, lh = 900, 80
  H = 170 + lh*len(items) + 60
  im = Image.new('RGB', (W, H), bg); d = ImageDraw.Draw(im)
  t = font(fk, 64); d.text((W//2, 70), title, font=t, fill=fg, anchor='mm')
  d.line((60, 125, W-60, 125), fill=fg, width=3)
  f = font(fk, 46 if fk not in ('pen','brush') else 54)
  for i, (n, p) in enumerate(items):
    y = 175 + i*lh
    d.text((80, y), n, font=f, fill=fg, anchor='lm')
    d.text((W-80, y), p, font=f, fill=fg, anchor='rm')
    # 점선 리더(실제 메뉴판에 흔함)
    nw = d.textlength(n, font=f); pw = d.textlength(p, font=f)
    for x in range(int(100+nw), int(W-100-pw), 18): d.ellipse((x, y+12, x+4, y+16), fill=fg)
  return im

def degrade(im, level):
  a = np.array(im)
  if level == 0: return Image.fromarray(a)
  h, w = a.shape[:2]
  # 원근: 휴대폰으로 비스듬히 찍은 것처럼
  j = 0.04*level
  src = np.float32([[0,0],[w,0],[w,h],[0,h]])
  dst = np.float32([[w*random.uniform(0,j), h*random.uniform(0,j)], [w*(1-random.uniform(0,j)), h*random.uniform(0,j)],
                    [w*(1-random.uniform(0,j)), h*(1-random.uniform(0,j))], [w*random.uniform(0,j), h*(1-random.uniform(0,j))]])
  M = cv2.getPerspectiveTransform(src, dst)
  a = cv2.warpPerspective(a, M, (w, h), borderMode=cv2.BORDER_REPLICATE)
  # 회전
  R = cv2.getRotationMatrix2D((w/2, h/2), random.uniform(-3, 3)*level, 1)
  a = cv2.warpAffine(a, R, (w, h), borderMode=cv2.BORDER_REPLICATE)
  # 조명 그라데이션(한쪽이 어두움)
  g = np.linspace(1.0, 1.0-0.3*level, w)[None, :, None]
  a = np.clip(a*g, 0, 255).astype(np.uint8)
  # 흐림·잡음
  a = cv2.GaussianBlur(a, (0, 0), 0.8*level)
  a = np.clip(a.astype(np.int16) + np.random.normal(0, 6*level, a.shape).astype(np.int16), 0, 255).astype(np.uint8)
  # 앱 업로드 한도(긴 변 1024px)와 비슷하게 축소 후 JPEG
  s = 1024/max(w, h) if level == 1 else 640/max(w, h)
  a = cv2.resize(a, (int(w*s), int(h*s)), interpolation=cv2.INTER_AREA)
  ok, b = cv2.imencode('.jpg', cv2.cvtColor(a, cv2.COLOR_RGB2BGR), [cv2.IMWRITE_JPEG_QUALITY, 80 if level == 1 else 55])
  return Image.fromarray(cv2.cvtColor(cv2.imdecode(b, 1), cv2.COLOR_BGR2RGB))

os.makedirs(os.path.join(WORK, 'syn'), exist_ok=True)
truth = {}
for mi, (title, items) in enumerate(MENUS):
  for st in STYLES:
    name = f'm{mi+1}_{st[0]}'
    degrade(render(title, items, st), st[4]).save(os.path.join(WORK, 'syn', f'{name}.png'))
    truth[name] = {'title': title, 'items': items, 'style': st[0], 'level': st[4]}
json.dump(truth, open(os.path.join(WORK, 'syn', 'truth.json'), 'w'), ensure_ascii=False, indent=1)
print(len(truth))
