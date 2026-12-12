import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { Miniflare } from 'miniflare';

test('Workers runtime forwards authenticated visit creation to the Supabase RPC', async t => {
  const source = name => readFile(new URL('../worker/' + name, import.meta.url), 'utf8');
  const storeId = '00000000-0000-4000-8000-000000000010';
  let upstream;
  const worker = new Miniflare({
    compatibilityDate: '2026-07-30',
    modules: [
      { type: 'ESModule', path: 'supabase.mjs', contents: await source('supabase.mjs') },
      { type: 'Text', path: 'visit-check.html', contents: await source('visit-check.html') },
    ],
    bindings: { SUPABASE_URL: 'https://project.example', SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_test' },
    outboundService: async request => {
      upstream = {url: request.url, auth: request.headers.get('authorization'), data: await request.json()};
      return Response.json({id: storeId});
    },
  });
  t.after(() => worker.dispose());
  const response = await worker.dispatchFetch('http://localhost/v1/visits', {
    method: 'POST',
    headers: {Authorization: 'Bearer test', 'Idempotency-Key': 'test-create-visit-01'},
    body: JSON.stringify({storeId, recordedDate: '2026-12-11', paidKrw: 1000}),
  });
  assert.equal(response.status, 201);
  assert.equal(upstream.url, 'https://project.example/rest/v1/rpc/food_diary_create_visit');
  assert.equal(upstream.auth, 'Bearer test');
  assert.equal(upstream.data.store_id_input, storeId);

  const calendar = month => worker.dispatchFetch('http://localhost/v1/visits?month=' + month, {
    headers:{Authorization:'Bearer test'},
  });
  assert.equal((await calendar('2024-13')).status,400);
  assert.equal((await calendar('2024-02')).status,200);
  assert.equal(upstream.url,'https://project.example/rest/v1/rpc/food_diary_calendar');
  assert.deepEqual(upstream.data,{month_input:'2024-02'});
  const candidateId = crypto.randomUUID();
  const vote = agrees => worker.dispatchFetch(`http://localhost/v1/stores/${storeId}/menus/votes`, {
    method: 'POST',
    headers: {Authorization:'Bearer test'},
    body: JSON.stringify({candidateId, agrees}),
  });
  assert.equal((await vote('false')).status, 400);
  assert.equal((await vote(false)).status, 200);
  assert.equal(upstream.url, 'https://project.example/rest/v1/rpc/food_diary_vote_menu');
  assert.deepEqual(upstream.data, {store_input:storeId, candidate_input:candidateId, agrees_input:false});
});
