import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { startWorker } from '../worker/dev.mjs';
import { menus, members, storeId } from '../worker/local-db.mjs';

const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l2UAAAAASUVORK5CYII=', 'base64');

test('local Worker persists a private diary, deduplicates requests and awards XP once per visit', async () => {
  const dataDir = await mkdtemp(join(tmpdir(), 'food-diary-worker-'));
  let runtime;
  const demo = 'food-diary-demo';
  const other = 'food-diary-other';

  async function call(path, expectedStatus, options = {}, token = demo) {
    const headers = new Headers(options.headers);
    if (token) headers.set('authorization', 'Bearer ' + token);
    const response = await fetch(new URL(path, runtime.url), { ...options, headers });
    if (response.status !== expectedStatus) {
      assert.fail(path + ' returned ' + response.status + ': ' + await response.text());
    }
    return response;
  }

  function post(path, expectedStatus, body, key = crypto.randomUUID(), token = demo) {
    return call(path, expectedStatus, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'idempotency-key': key },
      body: JSON.stringify(body),
    }, token);
  }

  async function upload(bytes) {
    const response = await post('/v1/uploads', 201, { kind: 'food', contentType: 'image/png', byteLength: bytes.length });
    const slot = await response.json();
    assert.equal(new URL(slot.url).origin, runtime.url.origin);
    await call(slot.url, 204, { method: 'PUT', headers: slot.headers, body: bytes });
    const confirmation = await call('/v1/uploads/' + slot.id + '/completion', 202, { method: 'PUT' });
    assert.deepEqual(await confirmation.json(), { id: slot.id, status: 'ready' });
    await call(slot.url, 409, { method: 'PUT', headers: slot.headers, body: bytes });
    return slot.id;
  }

  try {
    runtime = await startWorker({ dataDir });
    const month = '/v1/me/diary?month=2026-12';
    await call(month, 401, { headers: { 'x-member-id': members[demo] } }, '');
    await call('/v1/me/diary?month=2026-13', 400);

    const dateAndStore = { storeId, recordedDate: '2026-12-11', paidKrw: 18000 };
    const visitKey = crypto.randomUUID();
    const { id: visitId } = await (await post('/v1/visits', 201, dateAndStore, visitKey)).json();
    assert.equal((await (await post('/v1/visits', 201, dateAndStore, visitKey)).json()).id, visitId);
    await post('/v1/visits', 409, { ...dateAndStore, paidKrw: 999 }, visitKey);
    await post('/v1/visits', 400, { ...dateAndStore, recordedDate: '2026-02-30' });

    const draft = { visitId, menuId: menus[0][0], stars: 5, visibility: 'private' };
    await post('/v1/reviews', 400, draft);
    const photo = await upload(png);
    const review = { ...draft, foodUploadId: photo, body: '메모', tags: ['점심'] };
    await post('/v1/reviews', 400, { ...review, stars: 4.5 });
    await post('/v1/reviews', 404, review, undefined, other);
    const reviewKey = crypto.randomUUID();
    const [first, retry] = await Promise.all([
      post('/v1/reviews', 201, review, reviewKey).then(response => response.json()),
      post('/v1/reviews', 201, review, reviewKey).then(response => response.json()),
    ]);
    assert.equal(first.grantedXp, 40);
    assert.deepEqual(retry, first);
    await post('/v1/reviews', 409, review);
    // Use a different payload digest for the second photo of the same visit.
    const secondPhoto = await upload(Buffer.concat([png, Buffer.from([0])]));
    const second = await (await post('/v1/reviews', 201, { ...review, foodUploadId: secondPhoto, stars: 1 })).json();
    assert.equal(second.grantedXp, 0);
    assert.equal(second.xpStatus, 'already_awarded');

    await runtime.close();
    runtime = undefined;
    runtime = await startWorker({ dataDir });
    const ownDiary = await (await call(month, 200)).json();
    assert.equal(ownDiary.totalPaidKrw, 18000);
    assert.equal(ownDiary.visitsWithAmount, 1);
    assert.equal(ownDiary.visits.length, 1);
    const reviews = ownDiary.visits[0].reviews;
    assert.equal(reviews.length, 2);
    const original = reviews.find(review => review.id === first.reviewId);
    assert.deepEqual(original.tags, ['점심']);
    const image = await call(original.photoUrl, 200);
    assert.equal(image.headers.get('content-type'), 'image/png');
    assert.deepEqual(Buffer.from(await image.arrayBuffer()), png);
    await call(original.photoUrl, 404, { headers: { 'x-member-id': members[demo] } }, other);
    const otherDiary = await (await call(month, 200, {}, other)).json();
    assert.deepEqual(otherDiary.visits, []);
  } finally {
    await runtime?.close();
    await rm(dataDir, { recursive: true, force: true });
  }
});

test('local failures log only the server request ID and never driver details', async t => {
  const {localService} = await import('../worker/local-api.mjs');
  const log = t.mock.method(console,'error',()=>{});
  const requestId = crypto.randomUUID();
  const request = new Request('http://localhost/v1/me/diary?month=2026-01',{
    headers:{'x-request-id':requestId,'x-member-id':crypto.randomUUID()},
  });
  const db = {transaction:async()=>{ throw Object.assign(new Error('synthetic private detail'),{
    params:['private receipt','private coordinates','private photo url'],
  }); }};
  const res = await localService(db)(request);
  assert.equal(res.status,500);
  assert.equal(res.headers.get('cache-control'),'no-store');
  assert.deepEqual(await res.json(),{code:'INTERNAL_ERROR',message:'기록 처리 중 오류가 발생했습니다.',requestId});
  assert.equal(log.mock.callCount(),1);
  assert.deepEqual(log.mock.calls[0].arguments,['Local Worker request failed',requestId]);
});
