import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHandler } from './handler.mjs';
const request = (body) => new Request('https://example.test', {method: 'POST', body: JSON.stringify(body)});

test('rejects an oversized stream before verifying identity', async () => {
  let cancelled = false;
  const body = new ReadableStream({
    pull(controller) { controller.enqueue(new Uint8Array(8192)); },
    cancel() { cancelled = true; },
  });
  const handler = createHandler({
    verifyGoogleToken: async () => assert.fail('must not verify an oversized body'),
    lookupAccount: async () => assert.fail('must not query'),
  });
  const response = await handler(new Request('https://example.test', {
    method: 'POST', body, duplex: 'half',
  }));
  assert.equal(response.status, 413);
  assert.equal(cancelled, true);
});

test('rejects invalid Google proof before querying accounts', async () => {
  const handler = createHandler({verifyGoogleToken: async () => {throw Error('bad signature');},
    lookupAccount: async () => assert.fail('must not query')});
  assert.equal((await handler(request({id_token: 'forged', email: 'victim@example.com'}))).status, 401);
});
test('uses signed claims instead of caller supplied account identifiers', async () => {
  const handler = createHandler({verifyGoogleToken: async () => ({sub: 'google-123', email: 'owner@example.com', email_verified: true}),
    lookupAccount: async (sub, email) => {
      assert.equal(sub, 'google-123'); assert.equal(email, 'owner@example.com');
      return {linked: true, email_account: true};
    }});
  const response = await handler(request({id_token: 'verified', sub: 'other', email: 'victim@example.com'}));
  assert.deepEqual(await response.json(), {linked: true, email_account: true});
  assert.equal(response.headers.get('cache-control'), 'no-store');
});
test('unverified email is rejected', async () => {
  const handler = createHandler({verifyGoogleToken: async () => ({sub: '123', email: 'owner@example.com', email_verified: false}),
    lookupAccount: async () => assert.fail('must not query')});
  assert.equal((await handler(request({id_token: 'test'}))).status, 401);
});
test('database failures do not become new-account results or leak details', async () => {
  const handler = createHandler({verifyGoogleToken: async () => ({sub: '123', email: 'owner@example.com', email_verified: true}),
    lookupAccount: async () => {throw Error('private database response');}});
  const response = await handler(request({id_token: 'test'}));
  assert.equal(response.status, 503);
  assert.deepEqual(await response.json(), {code: 'account_check_unavailable'});
});
