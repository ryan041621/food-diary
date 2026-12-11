import {createServer} from 'node:http';
import {readFile, stat} from 'node:fs/promises';
import {extname, resolve, sep} from 'node:path';
import {Readable} from 'node:stream';
import {pipeline} from 'node:stream/promises';
import {fileURLToPath} from 'node:url';
import {startLocal} from './runtime.mjs';

const port = Number(process.env.FOOD_DIARY_PORT ?? 3000);
const webRoot = fileURLToPath(new URL('../app/build/web', import.meta.url));
const types = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm', '.json': 'application/json',
  '.png': 'image/png', '.otf': 'font/otf', '.ttf': 'font/ttf', '.woff2': 'font/woff2',
};
await stat(resolve(webRoot, 'index.html')).catch(() => {
  throw new Error('Build the client first with the fixture build command in README.md.');
});
const runtime = await startLocal();
const server = createServer(async (incoming, outgoing) => {
  try {
    const host = incoming.headers.host;
    if (![`127.0.0.1:${port}`, `localhost:${port}`].includes(host)) {
      outgoing.writeHead(400).end();
      return;
    }
    const url = new URL(incoming.url, `http://${host}`);
    if (url.origin !== `http://${host}`) {
      outgoing.writeHead(400).end();
      return;
    }
    const path = resolve(webRoot, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
    if (incoming.method === 'GET' && path.startsWith(webRoot + sep) && await stat(path).then(
      info => info.isFile(), () => false,
    )) {
      outgoing.writeHead(200, {'Content-Type': types[extname(path)] ?? 'application/octet-stream'});
      outgoing.end(await readFile(path));
      return;
    }
    const {method} = incoming;
    const response = await runtime.fetch(url.href, {
      method, headers: incoming.headers,
      ...(method === 'GET' || method === 'HEAD' ? {} : {body: incoming, duplex: 'half'}),
    });
    outgoing.writeHead(response.status, Object.fromEntries(response.headers));
    if (response.body) await pipeline(Readable.fromWeb(response.body), outgoing);
    else outgoing.end();
  } catch {
    if (!outgoing.headersSent) outgoing.writeHead(502);
    outgoing.end();
  }
});

try {
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(port, '127.0.0.1', resolve);
  });
} catch (error) {
  await runtime.close();
  throw error;
}
console.log(`Food Diary fixture app is listening on http://127.0.0.1:${port}`);
for (const signal of ['SIGINT', 'SIGTERM']) {
  process.once(signal, async () => {
    server.close();
    server.closeAllConnections();
    await runtime.close();
  });
}
