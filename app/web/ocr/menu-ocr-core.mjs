// 메뉴판 글자 인식 핵심 처리(PaddleOCR PP-OCRv5 검출 + 한국어 인식 모델).
// 브라우저와 Node 테스트가 함께 쓰도록 DOM 없이 RGBA 픽셀 배열만 다룬다.
// 처리 값은 RapidOCR 기본값을 따른다(docs/ocr-evaluation.md). 글자 방향 분류기는 쓰지 않는다:
// 메뉴판은 대부분 가로 글씨이고, 켜면 줄을 뒤집어 읽는 오류가 평가에서 확인됐다.

const DET_LIMIT = 736, DET_MAX = 1920, DET_THRESH = 0.3, BOX_THRESH = 0.5, UNCLIP = 1.6;
const REC_H = 48, REC_MIN_W = 320, REC_MAX_W = 2400, TEXT_SCORE = 0.5, MAX_BOXES = 300;

// 양선형 보간으로 (cx,cy) 중심, 축 u·v 방향의 사각형을 tw×th로 잘라 BGR 정규화 텐서(CHW)에 쓴다.
function sample(img, out, outW, outH, tw, th, cx, cy, ux, uy, scale) {
  const {width: W, height: H, data} = img;
  const plane = outW * outH;
  for (let y = 0; y < th; y++) {
    for (let x = 0; x < tw; x++) {
      const dx = (x + 0.5 - tw / 2) * scale, dy = (y + 0.5 - th / 2) * scale;
      let sx = cx + dx * ux - dy * uy - 0.5, sy = cy + dx * uy + dy * ux - 0.5;
      sx = Math.min(Math.max(sx, 0), W - 1); sy = Math.min(Math.max(sy, 0), H - 1);
      const x0 = Math.floor(sx), y0 = Math.floor(sy), x1 = Math.min(x0 + 1, W - 1), y1 = Math.min(y0 + 1, H - 1);
      const fx = sx - x0, fy = sy - y0;
      const o = y * outW + x;
      for (let c = 0; c < 3; c++) {
        const ch = 2 - c; // RGBA → BGR
        const v = (data[(y0 * W + x0) * 4 + ch] * (1 - fx) + data[(y0 * W + x1) * 4 + ch] * fx) * (1 - fy) +
                  (data[(y1 * W + x0) * 4 + ch] * (1 - fx) + data[(y1 * W + x1) * 4 + ch] * fx) * fy;
        out[c * plane + o] = (v / 255 - 0.5) / 0.5;
      }
    }
  }
}

export function detSize(width, height) {
  let ratio = Math.min(width, height) < DET_LIMIT ? DET_LIMIT / Math.min(width, height) : 1;
  if (Math.max(width, height) * ratio > DET_MAX) ratio = DET_MAX / Math.max(width, height);
  return [Math.max(32, Math.round(width * ratio / 32) * 32), Math.max(32, Math.round(height * ratio / 32) * 32)];
}

// 확률 지도 → 기울어진 글자 상자 목록. 연결 요소마다 주축(PCA)으로 회전 사각형을 구한다.
export function boxesFromMap(prob, w, h, scaleX, scaleY) {
  const mask = new Uint8Array(w * h);
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    // 2×2 팽창(RapidOCR use_dilation): 왼쪽·위 이웃 중 하나라도 넘으면 켠다
    const i = y * w + x;
    if (prob[i] > DET_THRESH || (x && prob[i - 1] > DET_THRESH) || (y && prob[i - w] > DET_THRESH) ||
        (x && y && prob[i - w - 1] > DET_THRESH)) mask[i] = 1;
  }
  const seen = new Uint8Array(w * h), stack = new Int32Array(w * h), boxes = [];
  for (let start = 0; start < w * h && boxes.length < MAX_BOXES; start++) {
    if (!mask[start] || seen[start]) continue;
    let top = 0, n = 0, sx = 0, sy = 0, sxx = 0, syy = 0, sxy = 0, score = 0;
    const pts = [];
    stack[top++] = start; seen[start] = 1;
    while (top) {
      const i = stack[--top], x = i % w, y = (i - x) / w;
      n++; sx += x; sy += y; sxx += x * x; syy += y * y; sxy += x * y; score += prob[i]; pts.push(i);
      for (const j of [x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, y > 0 ? i - w : -1, y < h - 1 ? i + w : -1])
        if (j >= 0 && mask[j] && !seen[j]) { seen[j] = 1; stack[top++] = j; }
    }
    if (n < 6 || score / n < BOX_THRESH) continue;
    const mx = sx / n, my = sy / n, cxx = sxx / n - mx * mx, cyy = syy / n - my * my, cxy = sxy / n - mx * my;
    // 가로 글씨 기준 ±20°만 허용: 짧은 단어는 주축이 흔들리므로 그 밖이면 수평으로 본다
    let angle = 0.5 * Math.atan2(2 * cxy, cxx - cyy);
    if (Math.abs(angle) > Math.PI / 9) angle = 0;
    const ux = Math.cos(angle), uy = Math.sin(angle);
    let a0 = Infinity, a1 = -Infinity, b0 = Infinity, b1 = -Infinity;
    for (const i of pts) {
      const x = i % w - mx, y = (i - i % w) / w - my;
      const a = x * ux + y * uy, b = -x * uy + y * ux;
      if (a < a0) a0 = a; if (a > a1) a1 = a; if (b < b0) b0 = b; if (b > b1) b1 = b;
    }
    let bw = a1 - a0 + 1, bh = b1 - b0 + 1;
    if (Math.min(bw, bh) < 3) continue;
    const d = bw * bh * UNCLIP / (2 * (bw + bh));
    bw += 2 * d; bh += 2 * d;
    if (Math.min(bw, bh) < 5) continue;
    const ca = (a0 + a1) / 2, cb = (b0 + b1) / 2;
    boxes.push({
      cx: (mx + ca * ux - cb * uy + 0.5) * scaleX, cy: (my + ca * uy + cb * ux + 0.5) * scaleY,
      w: bw * scaleX, h: bh * scaleY, angle,
    });
  }
  return boxes;
}

export function ctcDecode(logits, steps, classes, dict) {
  let text = '', last = 0, total = 0, count = 0;
  for (let t = 0; t < steps; t++) {
    let best = 0, bestV = -Infinity;
    const off = t * classes;
    for (let k = 0; k < classes; k++) if (logits[off + k] > bestV) { bestV = logits[off + k]; best = k; }
    if (best && best !== last) { text += best <= dict.length ? dict[best - 1] : ' '; total += bestV; count++; }
    last = best;
  }
  return {text: text.trim(), score: count ? total / count : 0};
}

// run(name, Float32Array, dims) → {data, dims}. 브라우저는 onnxruntime-web, 테스트는 Node에서 같은 함수를 넘긴다.
export async function recognize(img, run, dict) {
  const [dw, dh] = detSize(img.width, img.height);
  const det = new Float32Array(3 * dw * dh);
  resizeInto(img, det, dw, dh);
  const map = await run('det', det, [1, 3, dh, dw]);
  const boxes = boxesFromMap(map.data, dw, dh, img.width / dw, img.height / dh);
  const lines = [];
  for (const b of boxes) {
    const scale = b.h / REC_H;
    const tw = Math.min(REC_MAX_W, Math.max(1, Math.ceil(b.w / scale)));
    const outW = Math.max(REC_MIN_W, tw);
    const rec = new Float32Array(3 * REC_H * outW);
    sample(img, rec, outW, REC_H, tw, REC_H, b.cx, b.cy, Math.cos(b.angle), Math.sin(b.angle), scale);
    const out = await run('rec', rec, [1, 3, REC_H, outW]);
    const {text, score} = ctcDecode(out.data, out.dims[1], out.dims[2], dict);
    if (text && score >= TEXT_SCORE) lines.push({text, ...b});
  }
  return lines;
}

function resizeInto(img, out, dw, dh) {
  const {width: W, height: H, data} = img, plane = dw * dh, rx = W / dw, ry = H / dh;
  for (let y = 0; y < dh; y++) for (let x = 0; x < dw; x++) {
    const sx = Math.min(Math.max((x + 0.5) * rx - 0.5, 0), W - 1), sy = Math.min(Math.max((y + 0.5) * ry - 0.5, 0), H - 1);
    const x0 = Math.floor(sx), y0 = Math.floor(sy), x1 = Math.min(x0 + 1, W - 1), y1 = Math.min(y0 + 1, H - 1);
    const fx = sx - x0, fy = sy - y0;
    for (let c = 0; c < 3; c++) {
      const ch = 2 - c;
      const v = (data[(y0 * W + x0) * 4 + ch] * (1 - fx) + data[(y0 * W + x1) * 4 + ch] * fx) * (1 - fy) +
                (data[(y1 * W + x0) * 4 + ch] * (1 - fx) + data[(y1 * W + x1) * 4 + ch] * fx) * fy;
      out[c * plane + y * dw + x] = (v / 255 - 0.5) / 0.5;
    }
  }
}

// 전화번호(02-123-4567)의 끝자리를 가격으로 읽지 않도록 가격 앞은 공백·점선만 허용한다
const PRICE = /(?:^|[\s.·…:_~|])(\d{1,3}(?:[,.]\d{3})+|\d{4,7})\s*원?$/;
const LEADER = /[\s.·…:_\-~|]+$/;

// 같은 행의 조각(메뉴명·점선·가격)을 묶는다. 사진이 기울면 오른쪽 가격의 높이가 달라지므로
// 글자 상자 기울기의 중앙값으로 보정한다.
export function toRows(lines) {
  if (!lines.length) return [];
  const angles = lines.filter(l => l.w > 2 * l.h).map(l => l.angle).sort((a, b) => a - b);
  const tan = Math.tan(angles.length ? angles[angles.length >> 1] : 0);
  const items = lines.map(l => ({...l, y: l.cy - tan * l.cx})).sort((a, b) => a.y - b.y);
  const rows = [];
  for (const l of items) {
    const row = rows.at(-1);
    if (row && Math.abs(row.y - l.y) < Math.max(Math.min(row.h, l.h), 10) * 0.6) row.parts.push(l);
    else rows.push({y: l.y, h: l.h, parts: [l]});
  }
  return rows.map(r => r.parts.sort((a, b) => a.cx - b.cx).map(p => p.text).join(' '));
}

export function parseMenu(rows) {
  const items = [], seen = new Set();
  for (const row of rows) {
    const m = PRICE.exec(row.trim());
    if (!m) continue;
    const name = row.trim().slice(0, m.index).replace(LEADER, '').trim();
    const priceKrw = Number(m[1].replace(/[.,]/g, ''));
    if (!name || !/[가-힣A-Za-z]/.test(name) || priceKrw > 10000000) continue;
    const key = name.replace(/\s+/g, '') + '|' + priceKrw;
    if (seen.has(key)) continue;
    seen.add(key);
    items.push({name: name.slice(0, 120), priceKrw});
  }
  return items;
}
