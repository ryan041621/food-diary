// 메뉴판 글자 인식 진입점. 사진은 서버로 보내지 않고 이 기기의 브라우저에서만 읽는다.
// 화면이 멈추지 않도록 인식은 Web Worker에서 하고, 모델과 실행기는 처음 누를 때만 내려받는다.
(function () {
  if (typeof Worker !== 'function' || typeof createImageBitmap !== 'function' || typeof WebAssembly !== 'object') return;
  const MAX_SIDE = 1600;
  let worker = null, seq = 0;
  const waiting = new Map();
  function start() {
    if (worker) return worker;
    worker = new Worker(new URL('ocr/menu-ocr-worker.mjs', document.baseURI), {type: 'module'});
    worker.onmessage = event => {
      const job = waiting.get(event.data.id);
      if (!job) return;
      waiting.delete(event.data.id);
      if (event.data.error) job.reject(new Error(event.data.error));
      else job.resolve(JSON.stringify(event.data.items));
    };
    worker.onerror = () => {
      // 모델을 못 받았거나 실행기가 깨지면 다음 시도에서 새 Worker를 만든다
      for (const job of waiting.values()) job.reject(new Error('OCR_UNAVAILABLE'));
      waiting.clear();
      worker.terminate();
      worker = null;
    };
    return worker;
  }
  window.readMenuBoard = async function (bytes) {
    // 사진 방향(EXIF)을 반영해 그리고, 큰 사진은 긴 변 1600px로 줄인다
    const bitmap = await createImageBitmap(new Blob([bytes]), {imageOrientation: 'from-image'});
    const scale = Math.min(1, MAX_SIDE / Math.max(bitmap.width, bitmap.height));
    const width = Math.max(1, Math.round(bitmap.width * scale)), height = Math.max(1, Math.round(bitmap.height * scale));
    const canvas = document.createElement('canvas');
    canvas.width = width; canvas.height = height;
    const context = canvas.getContext('2d', {willReadFrequently: true});
    context.drawImage(bitmap, 0, 0, width, height);
    bitmap.close?.();
    const pixels = context.getImageData(0, 0, width, height).data;
    const id = ++seq;
    return new Promise((resolve, reject) => {
      waiting.set(id, {resolve, reject});
      start().postMessage({id, width, height, pixels}, [pixels.buffer]);
    });
  };
})();
