import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {test} from 'node:test';
import sharp from 'sharp';
import {menu, otherMenu, startLocal, store} from '../local/runtime.mjs';

const owner = 'local-food-diary-owner';
const other = 'local-food-diary-other';
const recordedDate = '2026-11-25';

test('workerd first visit through PostgreSQL', async t => {
  let clock = new Date('2026-12-11T14:59:59.000Z');
  const runtime = await startLocal({now: () => clock});
  t.after(() => runtime.close());
  async function request(path, {expected = 200, method = 'GET', token = owner, key, data, bytes,
    type = 'image/png'} = {}) {
    const headers = {};
    if (token) headers.Authorization = `Bearer ${token}`;
    if (key) headers['Idempotency-Key'] = key;
    if (data) headers['Content-Type'] = 'application/json';
    if (bytes) headers['Content-Type'] = type;
    const target = path.startsWith('/') ? `/v1${path}` : path;
    const response = await runtime.fetch(new URL(target, 'http://food-diary.local').href, {
      method, headers, body: data ? JSON.stringify(data) : bytes,
    });
    assert.match(response.headers.get('Cache-Control') ?? '', /no-store/);
    if (response.status !== expected) {
      assert.fail(`${method} ${new URL(path, 'http://food-diary.local').pathname}: expected ${expected}, got ${response.status} ${await response.text()}`);
    }
    if (expected === 204) return;
    return response.headers.get('Content-Type')?.startsWith('image/')
      ? Buffer.from(await response.arrayBuffer()) : response.json();
  }
  const post = (path, data, options = {}) =>
    request(path, {method: 'POST', expected: 201, key: randomUUID(), data, ...options});
  const visit = (paidKrw = null, options) => post('/visits', {storeId: store, recordedDate, paidKrw}, options);
  const makeImage = shade => sharp({
    create: {width: 4, height: 4, channels: 3, background: {r: shade, g: 60, b: 20}},
  }).withMetadata().png().toBuffer();
  const reserve = (bytes, options = {}) => post('/uploads',
    {kind: 'food', contentType: 'image/png', byteLength: bytes.length}, options);
  const send = (slot, bytes, options = {}) =>
    request(slot.url, {method: 'PUT', expected: 204, bytes, ...options});
  const complete = (slot, options = {}) =>
    request(`/uploads/${slot.id}/completion`, {method: 'PUT', expected: 202, ...options});
  const photo = async (shade, token = owner) => {
    const bytes = await makeImage(shade);
    const slot = await reserve(bytes, {token});
    await send(slot, bytes, {token});
    assert.deepEqual(await complete(slot, {token}), {id: slot.id, status: 'ready'});
    return slot.id;
  };
  const reviewInput = (visitId, foodUploadId, stars = 5) =>
    ({visitId, menuId: menu, foodUploadId, stars, visibility: 'private'});

  let firstVisit;
  let firstReview;
  let firstUpload;
  await t.test('auth, normalized replay, and visit date are server-controlled', async () => {
    await request('/me/diary?month=2026-11', {token: null, expected: 401});
    await request('/me', {token: 'fake-token', expected: 401});
    const key = randomUUID();
    const data = {storeId: store, recordedDate, paidKrw: 18000};
    const responses = await Promise.all([
      post('/visits', data, {key}),
      post('/visits', {paidKrw: 18000, recordedDate, storeId: store.toUpperCase()}, {key}),
    ]);
    [firstVisit] = responses;
    assert.deepEqual(responses[1], firstVisit);
    assert.equal(firstVisit.recordedDate, recordedDate);
    assert.equal((await post('/visits', {...data, paidKrw: 1}, {key, expected: 409})).code, 'IDEMPOTENCY_CONFLICT');
    assert.notEqual((await post('/visits', data, {key, token: other})).id, firstVisit.id);
    await post('/visits', {...data, recordedDate: '2026-02-30'}, {expected: 400});
    await post('/visits', {...data, memberId: firstVisit.id}, {expected: 400});
  });

  await t.test('photo readiness, MIME, length, expiry, ownership and immutable completion', async () => {
    const bytes = await makeImage(1);
    const key = randomUUID();
    const slot = await reserve(bytes, {key});
    assert.deepEqual(await reserve(bytes, {key}), slot);
    firstUpload = slot.id;
    await send(slot, bytes, {token: other, expected: 404});
    await complete(slot, {expected: 409});
    await request(`/uploads/${slot.id}`, {token: other, expected: 404});
    await complete(slot, {token: other, expected: 404});
    assert.equal((await request(`/uploads/${slot.id}`)).status, 'pending');
    await send(slot, Buffer.from('wrong size'), {expected: 400});
    await send(slot, bytes, {type: 'image/jpeg', expected: 400});
    await send(slot, Buffer.alloc(bytes.length));
    await complete(slot, {expected: 422});
    await send(slot, bytes);
    await send(slot, bytes);
    await complete(slot);
    assert.deepEqual(await complete(slot), {id: slot.id, status: 'ready'});
    await send(slot, bytes, {expected: 409});
    assert.equal((await request(`/uploads/${slot.id}`)).status, 'ready');
    const duplicate = await reserve(bytes);
    await send(duplicate, bytes);
    assert.equal((await complete(duplicate, {expected: 409})).code, 'PHOTO_DUPLICATE');

    const temporary = await reserve(bytes);
    const previousClock = clock;
    clock = new Date(+clock + 15 * 60 * 1000);
    assert.equal((await request(`/uploads/${temporary.id}`)).status, 'rejected');
    await send(temporary, bytes, {expected: 409});
    clock = previousClock;
  });

  await t.test('exactly one owned photo and integer stars, with atomic review replays', async () => {
    const input = reviewInput(firstVisit.id, firstUpload);
    const {foodUploadId, ...missing} = input;
    for (const bad of [missing, {...input, foodUploadId: [foodUploadId, randomUUID()]},
      {...input, extraPhoto: randomUUID()}, ...[0, 6, 2.5, '5'].map(stars => ({...input, stars})),
      {...input, menuId: otherMenu}]) {
      await post('/reviews', bad, {expected: 400});
    }
    const pending = await reserve(await makeImage(22));
    assert.equal((await post('/reviews', {...input, foodUploadId: pending.id}, {expected: 409})).code, 'UPLOAD_NOT_READY');
    await post('/reviews', {...input, foodUploadId: await photo(30, other)}, {expected: 404});
    assert.equal((await post('/reviews', input, {token: other, expected: 422})).code, 'VISIT_MISMATCH');
    const key = randomUUID();
    const results = await Promise.all([
      post('/reviews', input, {key}),
      post('/reviews', {...input, tags: []}, {key}),
    ]);
    [firstReview] = results;
    assert.deepEqual(results[1], firstReview);
    assert.equal(firstReview.grantedXp, 40);
    await post('/reviews', {...input, stars: 1}, {key, expected: 409});
    assert.equal((await post('/reviews', input, {expected: 409})).code, 'PHOTO_DUPLICATE');

    const additional = await post('/reviews', reviewInput(firstVisit.id, await photo(2), 1));
    assert.equal(additional.grantedXp, 0);
    assert.equal(additional.xpStatus, 'already_awarded');
    const diary = await request('/me/diary?month=2026-11');
    assert.equal(diary.totalPaidKrw, 18000);
    assert.equal(diary.visitsWithAmount, 1);
    assert.equal(diary.visits.length, 1);
    assert.deepEqual(diary.visits[0].reviews.map(item => item.stars).sort(), [1, 5]);
  });

  await t.test('private diary, direct review and photo URLs and photo metadata', async () => {
    const path = `/reviews/${firstReview.reviewId}`;
    const ownReview = await request(path);
    for (const token of [other, null]) {
      await request(path, {token, expected: 404});
      await request(ownReview.photoUrl, {token, expected: 404});
    }
    assert.deepEqual(await request('/me/diary?month=2026-11', {token: other}),
      {month: '2026-11', visits: [], totalPaidKrw: null, visitsWithAmount: 0});
    const image = await request(ownReview.photoUrl);
    const metadata = await sharp(image).metadata();
    const uploaded = await sharp(await makeImage(1)).metadata();
    assert.ok(uploaded.exif || uploaded.icc);
    assert.equal(metadata.exif, undefined);
    assert.equal(metadata.icc, undefined);
    assert.equal(metadata.width, 4);
    assert.equal(ownReview.paidKrw, undefined);
    assert.equal(ownReview.receiptUploadId, undefined);
    const change = visibility => request(path, {method: 'PATCH', data: {visibility}});
    await change('public');
    const publicReview = await request(path, {token: null});
    assert.equal(publicReview.paidKrw, undefined);
    assert.deepEqual(await request(ownReview.photoUrl, {token: other}), image);
    await change('private');
    await request(ownReview.photoUrl, {token: other, expected: 404});
    const catalog = await request('/search?q=');
    assert.equal(catalog.stores.find(item => item.id === store).reviewCount, 0);
    assert.equal((await request('/search/naver?q=test', {expected: 503})).code, 'PROVIDER_UNAVAILABLE');
  });

  await t.test('parallel visits claim five Korean-day XP slots and save the sixth review', async () => {
    const candidates = await Promise.all([3, 4, 5, 6, 7].map(async shade => ({
      visit: await visit(shade === 3 ? 0 : null), upload: await photo(shade),
    })));
    const results = await Promise.all(candidates.map(({visit, upload}) =>
      post('/reviews', reviewInput(visit.id, upload))));
    assert.deepEqual(results.map(result => result.grantedXp).sort((a, b) => a - b), [0, 40, 40, 40, 40]);
    const progress = await request('/me/progress');
    assert.equal(progress.xp, 200);
    assert.equal(progress.todaySlotsUsed, 5);
    const cappedVisit = candidates[results.findIndex(result => result.xpStatus === 'daily_limit')].visit;
    const before = await request('/me/diary?month=2026-11');
    assert.equal(before.visits.length, 6);
    assert.equal(before.totalPaidKrw, 18000);
    assert.equal(before.visitsWithAmount, 2);
    assert.ok(before.visits.some(entry => entry.visit.id === cappedVisit.id));

    clock = new Date('2026-12-11T15:00:00.000Z');
    assert.equal((await request('/me/progress')).todaySlotsUsed, 0);
    const lateReview = await post('/reviews', reviewInput(cappedVisit.id, await photo(8)));
    assert.equal(lateReview.xpStatus, 'daily_limit');
    const next = await visit();
    const nextUploads = await Promise.all([9, 10].map(shade => photo(shade)));
    const [nextReview, extra] = await Promise.all(nextUploads.map(upload =>
      post('/reviews', reviewInput(next.id, upload))));
    assert.equal(nextReview.grantedXp + extra.grantedXp, 40);
    assert.equal((await request('/me/progress')).xp, 240);
    assert.equal((await request('/me/progress')).todaySlotsUsed, 1);
    assert.equal((await request('/me/diary?month=2026-12')).visits.length, 0);

    const path = `/reviews/${nextReview.reviewId}`;
    await request(path, {method: 'DELETE', token: other, expected: 404});
    await request(path, {method: 'DELETE', expected: 204});
    await request(path, {method: 'DELETE', expected: 204});
    await request(`${path}/photo`, {expected: 404});
    await post('/reviews', reviewInput(next.id, nextUploads[0]), {expected: 409});
    const replacement = await post('/reviews', reviewInput(next.id, await photo(11)));
    assert.equal(replacement.grantedXp, 0);
    assert.equal((await request('/me/progress')).xp, 240);
  });
});
