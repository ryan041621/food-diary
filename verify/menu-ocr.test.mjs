// 메뉴판 글자 인식 후처리(앱 web/ocr/menu-ocr-core.mjs). 모델 실행 정확도는 docs/ocr-evaluation.md 참조.
import test from 'node:test';
import assert from 'node:assert/strict';
import {boxesFromMap, ctcDecode, detSize, parseMenu, toRows} from '../app/web/ocr/menu-ocr-core.mjs';

test('detector input keeps small photos readable and caps large ones', () => {
  assert.deepEqual(detSize(512, 388), [960, 736]);
  assert.deepEqual(detSize(1024, 768), [1024, 768]);
  const [w, h] = detSize(4000, 3000);
  assert.ok(w <= 1920 && w % 32 === 0 && h % 32 === 0);
});

test('probability map becomes one box per text line, including tilted lines', () => {
  const w = 200, h = 80, prob = new Float32Array(w * h);
  for (let x = 20; x < 120; x++) for (let y = 10; y < 20; y++) prob[y * w + x] = 0.9;
  // 약 5° 기울어진 줄
  for (let x = 30; x < 180; x++) { const y0 = 50 + Math.round((x - 30) * Math.tan(Math.PI / 36)); for (let y = y0; y < y0 + 8; y++) prob[y * w + x] = 0.9; }
  // 확률이 낮은 얼룩은 버린다
  for (let x = 150; x < 160; x++) for (let y = 5; y < 15; y++) prob[y * w + x] = 0.35;
  const boxes = boxesFromMap(prob, w, h, 2, 2).sort((a, b) => a.cy - b.cy);
  assert.equal(boxes.length, 2);
  assert.ok(Math.abs(boxes[0].angle) < 0.01);
  assert.ok(Math.abs(boxes[0].cx - 140) < 4 && Math.abs(boxes[0].cy - 30) < 4);
  assert.ok(boxes[0].w > 200 && boxes[0].h > 20, 'unclipped beyond the text core');
  assert.ok(Math.abs(boxes[1].angle - Math.PI / 36) < 0.03);
});

test('CTC decoding drops blanks and repeats and maps the space class', () => {
  const dict = ['가', '나'], classes = 4, seq = [1, 1, 0, 1, 2, 3, 2];
  const logits = new Float32Array(seq.length * classes);
  seq.forEach((k, t) => { logits[t * classes + k] = 1; });
  assert.equal(ctcDecode(logits, seq.length, classes, dict).text, '가가나 나');
});

test('rows join a name and its price across a tilted photo', () => {
  const tan = Math.tan(Math.PI / 30);
  const at = (text, cx, row) => ({text, cx, cy: 100 + row * 60 + cx * tan, w: text.length * 30, h: 40, angle: Math.PI / 30});
  const rows = toRows([at('9,000', 800, 0), at('김치찌개', 150, 0), at('공기밥', 140, 1), at('1,000', 800, 1), at('대륭식당', 400, -1.5)]);
  assert.deepEqual(rows, ['대륭식당', '김치찌개 9,000', '공기밥 1,000']);
  assert.deepEqual(toRows([]), []);
});

test('menu parsing keeps name and price pairs only', () => {
  assert.deepEqual(parseMenu([
    '대륭식당', '김치찌개 ........ 9,000', '딸기스무디 6.500', '수육(대) 25000원', '공기밥 1,000',
    '공기밥 1,000', '12,000', '전화 02-123-4567', '오늘의 백반 ··· 9,000',
  ]), [
    {name: '김치찌개', priceKrw: 9000}, {name: '딸기스무디', priceKrw: 6500}, {name: '수육(대)', priceKrw: 25000},
    {name: '공기밥', priceKrw: 1000}, {name: '오늘의 백반', priceKrw: 9000},
  ]);
});
