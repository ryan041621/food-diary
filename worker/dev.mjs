import { Miniflare } from 'miniflare';
import { fileURLToPath } from 'node:url';
import { members, openDatabase } from './local-db.mjs';
import { localService } from './local-api.mjs';

export async function startWorker({ dataDir, port = 0 } = {}) {
  const db = await openDatabase(dataDir);
  let worker;
  try {
    worker = new Miniflare({
      host: '127.0.0.1',
      port,
      workers: [{
        name: 'food-diary',
        modules: true,
        scriptPath: fileURLToPath(new URL('./index.mjs', import.meta.url)),
        compatibilityDate: '2026-07-30',
        bindings: { LOCAL_MEMBERS: members },
        serviceBindings: { LOCAL_SERVICE: localService(db) },
      }],
    });
    const url = await worker.ready;
    return {
      url,
      async close() {
        try {
          await worker.dispose();
        } finally {
          await db.close();
        }
      },
    };
  } catch (error) {
    await worker?.dispose();
    await db.close();
    throw error;
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const runtime = await startWorker({
    dataDir: fileURLToPath(new URL('../.food-diary-local/', import.meta.url)),
    port: Number(process.env.FOOD_DIARY_PORT ?? 8787),
  });
  console.log('Food Diary Worker: ' + new URL('/prototype.html', runtime.url));
  for (const signal of ['SIGINT', 'SIGTERM']) process.once(signal, () => void runtime.close());
}
