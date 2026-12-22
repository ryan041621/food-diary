// 메뉴판 글자 인식 정적 자산을 .ocr-assets/ocr/에 모은다(Git에 넣지 않는 큰 파일).
// 모델은 RapidOCR v3.10.0 배포본(Apache-2.0)을 해시로 확인하고, 실행기는 고정 버전 onnxruntime-web에서 복사한다.
// 사용: node --use-env-proxy scripts/fetch_ocr_assets.mjs   (이미 받은 파일은 해시만 확인)
import {createHash} from 'node:crypto';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
export const ocrDir = join(root, '.ocr-assets');
const base = 'https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/';
export const MODELS = [
  {file: 'models/det.onnx', url: base + 'det/ch_PP-OCRv5_det_mobile.onnx',
    sha256: '4d97c44a20d30a81aad087d6a396b08f786c4635742afc391f6621f5c6ae78ae'},
  {file: 'models/rec-korean.onnx', url: base + 'rec/korean_PP-OCRv5_rec_mobile.onnx',
    sha256: 'cd6e2ea50f6943ca7271eb8c56a877a5a90720b7047fe9c41a2e541a25773c9b'},
];
// 스레드 없는 WebAssembly 실행기만 쓴다(WebGPU·JSEP 변형은 25MB 정적 자산 한도를 넘는다)
export const RUNTIME = ['ort.wasm.min.mjs', 'ort-wasm-simd-threaded.mjs', 'ort-wasm-simd-threaded.wasm'];
const sha = bytes => createHash('sha256').update(bytes).digest('hex');

export async function fetchOcrAssets() {
  await mkdir(join(ocrDir, 'ocr/models'), {recursive: true});
  await mkdir(join(ocrDir, 'ocr/ort'), {recursive: true});
  for (const model of MODELS) {
    const target = join(ocrDir, 'ocr', model.file);
    const existing = await readFile(target).catch(() => null);
    if (existing && sha(existing) === model.sha256) continue;
    const response = await fetch(model.url);
    if (!response.ok) throw new Error(`${model.url}: HTTP ${response.status}`);
    const bytes = new Uint8Array(await response.arrayBuffer());
    if (sha(bytes) !== model.sha256) throw new Error(model.file + ' hash mismatch');
    await writeFile(target, bytes);
  }
  const dist = join(root, 'node_modules/onnxruntime-web/dist');
  for (const name of RUNTIME) await copyFile(join(dist, name), join(ocrDir, 'ocr/ort', name));
  return ocrDir;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  console.log('OCR assets ready · ' + await fetchOcrAssets());
}
