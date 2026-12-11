import assert from 'node:assert/strict';
import {test} from 'node:test';
import {identify} from '../worker/auth.mjs';

const member = '10000000-0000-4000-8000-000000000001';
const request = authorization => new Request('https://diary.example/v1/me', {
  headers: {Authorization: authorization},
});
const fixtureRequest = request('Bearer local-food-diary-owner');
const fixtureAuth = {async fetch() { return Response.json({memberId: member}); }};
const hosted = {SUPABASE_URL: 'https://diary.supabase.example', SUPABASE_PUBLISHABLE_KEY: 'publishable-test'};

test('fixture identity requires an explicit local Worker binding', async () => {
  await assert.rejects(identify(fixtureRequest, {AUTH: fixtureAuth}), {status: 503});
  assert.equal(await identify(fixtureRequest, {
    AUTH: fixtureAuth, FOOD_DIARY_LOCAL_FIXTURES: 'true',
  }), member);
});

test('a hosted Worker checks the user with Supabase using the original bearer', async () => {
  const bearer = 'Bearer supabase-session';
  const user = await identify(request(bearer), hosted, async (url, options) => {
    assert.equal(url.href, 'https://diary.supabase.example/auth/v1/user');
    assert.equal(options.redirect, 'error');
    assert.equal(options.headers.Authorization, bearer);
    assert.equal(options.headers.apikey, hosted.SUPABASE_PUBLISHABLE_KEY);
    return Response.json({id: member});
  });
  assert.equal(user, member);
});

test('an invalid or incomplete hosted session cannot fall back to fixtures', async () => {
  const env = {...hosted, FOOD_DIARY_LOCAL_FIXTURES: 'true', AUTH: fixtureAuth};
  await assert.rejects(identify(fixtureRequest, env, async () => new Response(null, {status: 401})), {status: 401});
  await assert.rejects(identify(fixtureRequest, {...env, SUPABASE_PUBLISHABLE_KEY: ''}), {status: 503});
  await assert.rejects(identify(fixtureRequest, {...env, SUPABASE_URL: 'http://invalid.example'}), {status: 503});
});
