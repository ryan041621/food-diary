import {randomBytes} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {createServer} from 'node:net';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import EmbeddedPostgres from 'embedded-postgres';
import {build} from 'esbuild';
import {convertV4MiniflareOptions, Miniflare} from 'miniflare';
import sharp from 'sharp';

export const members = {
  'local-food-diary-owner': '10000000-0000-4000-8000-000000000001',
  'local-food-diary-other': '10000000-0000-4000-8000-000000000002',
};
export const store = '20000000-0000-4000-8000-000000000001';
export const menu = '30000000-0000-4000-8000-000000000001';
export const otherMenu = '30000000-0000-4000-8000-000000000003';

const sql = await Promise.all(['../db/core.sql', '../db/first_visit.sql', './fixtures.sql']
  .map(path => readFile(new URL(path, import.meta.url), 'utf8')));

async function freePort() {
  const server = createServer();
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const {port} = server.address();
  await new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
  return port;
}

async function normalizedImage(request) {
  try {
    const input = Buffer.from(await request.arrayBuffer());
    const image = sharp(input, {limitInputPixels: 12000000, failOn: 'warning'});
    const metadata = await image.metadata();
    if (`image/${metadata.format}` !== request.headers.get('Content-Type') || (metadata.pages ?? 1) > 1) {
      return new Response(null, {status: 422});
    }
    const pixels = await image.autoOrient().toColourspace('srgb').png().toBuffer();
    return new Response(pixels, {headers: {'Content-Type': 'image/png'}});
  } catch {
    return new Response(null, {status: 422});
  }
}

export async function startLocal({now = () => new Date()} = {}) {
  const port = await freePort();
  const directory = await mkdtemp(join(tmpdir(), 'food-diary-'));
  const password = randomBytes(24).toString('hex');
  const postgres = new EmbeddedPostgres({
    databaseDir: join(directory, 'db'), user: 'diary', password, port,
    authMethod: 'scram-sha-256', postgresFlags: ['-h', '127.0.0.1'],
    initdbFlags: ['--locale=C', '--encoding=UTF8'],
    autoRehydrateSymlinks: true, onLog: () => {},
  });
  let worker;
  let started = false;
  async function close() {
    try {
      await worker?.dispose();
    } finally {
      if (started) await postgres.stop();
      await rm(directory, {recursive: true, force: true});
    }
  }
  try {
    await postgres.initialise();
    await postgres.start();
    started = true;
    const client = postgres.getPgClient();
    await client.connect();
    try {
      for (const migration of sql) await client.query(migration);
    } finally {
      await client.end();
    }
    const {outputFiles} = await build({
      entryPoints: [new URL('../worker/index.mjs', import.meta.url).pathname],
      bundle: true, platform: 'node', format: 'esm', write: false,
      banner: {js: "import { createRequire } from 'node:module'; const require = createRequire(import.meta.url);"},
    });
    worker = new Miniflare(convertV4MiniflareOptions({
      modules: true, script: outputFiles[0].text,
      compatibilityDate: '2026-12-01', compatibilityFlags: ['nodejs_compat'],
      bindings: {
        FOOD_DIARY_LOCAL_FIXTURES: 'true',
        DATABASE_URL: `postgres://diary:${password}@127.0.0.1:${port}/postgres`,
      },
      serviceBindings: {
        AUTH: request => {
          const token = /^Bearer (.+)$/.exec(request.headers.get('Authorization') ?? '')?.[1];
          return Object.hasOwn(members, token)
            ? Response.json({memberId: members[token]}) : new Response(null, {status: 401});
        },
        CLOCK: () => new Response(now().toISOString()),
        IMAGES: normalizedImage,
      },
    }));
    await worker.ready;
    return {fetch: (...args) => worker.dispatchFetch(...args), close};
  } catch (error) {
    await close();
    throw error;
  }
}
