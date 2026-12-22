// 메뉴판 글자 인식 Web Worker. 실행기(onnxruntime-web)와 모델은 Worker 정적 자산 /ocr/ort, /ocr/models에서 받는다.
// 파일 목록과 해시는 scripts/fetch_ocr_assets.mjs가 관리한다.
import {recognize, toRows, parseMenu} from './menu-ocr-core.mjs';

let ready = null;
function load() {
  ready ??= (async () => {
    const base = new URL('./', import.meta.url);
    const ort = await import(new URL('ort/ort.wasm.min.mjs', base).href);
    ort.env.wasm.wasmPaths = new URL('ort/', base).href;
    // SharedArrayBuffer가 없는 일반 페이지에서는 한 스레드로 돈다
    ort.env.wasm.numThreads = self.crossOriginIsolated ? Math.min(4, navigator.hardwareConcurrency || 1) : 1;
    const fetchBytes = async path => {
      const response = await fetch(new URL(path, base));
      if (!response.ok) throw new Error('OCR_ASSET ' + response.status);
      return new Uint8Array(await response.arrayBuffer());
    };
    const [det, rec, dictText] = await Promise.all([
      fetchBytes('models/det.onnx').then(b => ort.InferenceSession.create(b)),
      fetchBytes('models/rec-korean.onnx').then(b => ort.InferenceSession.create(b)),
      fetch(new URL('korean_dict.txt', base)).then(r => r.text()),
    ]);
    const sessions = {det, rec};
    const dict = dictText.split('\n');
    if (dict.at(-1) === '') dict.pop();
    const run = async (name, data, dims) => {
      const session = sessions[name];
      const output = await session.run({[session.inputNames[0]]: new ort.Tensor('float32', data, dims)});
      const tensor = output[session.outputNames[0]];
      return {data: tensor.data, dims: tensor.dims};
    };
    return {run, dict};
  })();
  ready.catch(() => { ready = null; });
  return ready;
}

self.onmessage = async event => {
  const {id, width, height, pixels} = event.data;
  try {
    const {run, dict} = await load();
    const lines = await recognize({width, height, data: pixels}, run, dict);
    self.postMessage({id, items: parseMenu(toRows(lines))});
  } catch (error) {
    self.postMessage({id, error: String(error?.message || error).slice(0, 200)});
  }
};
