import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import {Miniflare} from 'miniflare';
import api from '../api/openapi.json' with {type:'json'};
import {renderIndex} from '../scripts/api-index.mjs';

const uuid = '00000000-0000-4000-8000-000000000001';
const source = name => readFile(new URL('../worker/' + name, import.meta.url), 'utf8');

// Expand the route forms used by the hosted Worker. Fail on unfamiliar patterns
// so a new router syntax cannot silently drop a route from this check.
function expand(pattern) {
  const group = /\(([^()]+)\)(\?)?/.exec(pattern);
  if (!group) {
    assert.match(pattern, /^\/v1\/[\w/-]+$/);
    return [pattern];
  }
  const variants = group[1].split('|');
  if (group[2]) variants.push('');
  return variants.flatMap(value => expand(pattern.replace(group[0], value)));
}

function candidates(code) {
  const paths = new Set();
  for (const [,path,id] of code.matchAll(/['"`](\/v1\/[^'"`]*?)['"`](\s*\+\s*id\b)?/g)) {
    paths.add(path + (id ? uuid : ''));
  }
  for (const [,pattern] of code.matchAll(/\/\^(.*?)\$\/\.exec\(path\)/g)) {
    const template = pattern.replaceAll('\\/', '/').replaceAll('([^/]+)', uuid);
    for (const path of expand(template)) paths.add(path);
  }
  return paths;
}

test('hosted /v1 routes, verbs and anonymous access match OpenAPI', async t => {
  const code = await source('supabase.mjs');
  const worker = new Miniflare({
    compatibilityDate:'2026-07-30',
    modules: await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','public-restaurants.mjs','photo-cleanup.mjs','visit-check.html']
      .map(async path => ({path, type:path.endsWith('.html') ? 'Text' : 'ESModule', contents:await source(path)}))),
    // No credentials, storage, or external calls, including for public GETs.
    outboundService: () => new Response(null,{status:503}),
  });
  t.after(() => worker.dispose());
  const expected = new Map();
  const paths = candidates(code);
  for (const [path, ops] of Object.entries(api.paths)) {
    const url = '/v1' + path.replace(/\{\w+\}/g, uuid);
    assert.ok(paths.has(url), 'Missing Worker path or unsupported template: ' + path);
    for (const [verb, op] of Object.entries(ops)) {
      assert.ok(op.summary?.trim(), path);
      for (const [status, response] of Object.entries(op.responses)) {
        if (status.startsWith('2') && status !== '204') {
          assert.ok(Object.keys(response.content ?? {}).length, op.operationId + ' response ' + status);
        }
      }
      const anonymous = (op.security ?? api.security).some(rule => !Object.keys(rule).length);
      expected.set(verb.toUpperCase() + ' ' + url, anonymous ? 'public' : 'member');
    }
  }
  const actual = new Map();
  for (const path of paths) {
    // The shared reaction regex also matches two invalid resource/action pairs.
    if (path.endsWith('/like') && path.startsWith('/v1/members/') ||
        path.endsWith('/follow') && path.startsWith('/v1/reviews/')) continue;
    for (const method of ['GET','POST','PUT','PATCH','DELETE']) {
      const response = await worker.dispatchFetch('https://diary.test' + path, {method});
      const body = await response.json();
      if (response.status === 404 && body.code === 'NOT_FOUND' && body.message === '경로를 확인해 주세요.') continue;
      actual.set(method + ' ' + path, response.status === 401 ? 'member' : 'public');
    }
  }
  assert.deepEqual(actual, expected);
});

test('Korean API index is current', async () => {
  const doc = await readFile(new URL('../docs/api.md', import.meta.url),'utf8');
  assert.ok(doc.includes(renderIndex()), 'Run node scripts/api-index.mjs and review docs/api.md');
});
