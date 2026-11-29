import test from 'node:test';
import assert from 'node:assert/strict';
import {createHandler} from './handler.mjs';

const config = {
  serverUrl: 'wss://computer.example.ts.net/ws/transcribe',
  signingSecret: 'test-secret-that-is-longer-than-32-characters',
  getUser: async () => ({id: 'verified-user'}),
  issueTicket: async () => 'short-lived-ticket',
  now: () => 1000,
};
const request = (authorization = 'Bearer user-session') => new Request('https://backend/transcription-session', {
  method: 'POST', headers: {Authorization: authorization},
  body: JSON.stringify({url: 'wss://attacker.example/ws/transcribe', sub: 'other-user'}),
});

test('returns backend destination and scoped ticket using verified identity', async () => {
  let claims;
  const handler = createHandler({...config, issueTicket: async (value) => {claims = value; return 'ticket';}});
  const response = await handler(request());
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Cache-Control'), 'no-store');
  assert.deepEqual(await response.json(), {url: config.serverUrl, token: 'ticket', expires_at: 1060});
  assert.equal(claims.sub, 'verified-user');
  assert.equal(claims.aud, 'jm-whisper');
  assert.equal(claims.scope, 'transcribe');
  assert.equal(claims.exp - claims.iat, 60);
  assert.ok(claims.jti);
});

test('missing and invalid sessions cannot get a ticket', async () => {
  assert.equal((await createHandler(config)(request(''))).status, 401);
  for (const user of [null, {}, {id: 'anonymous', is_anonymous: true}]) {
    const handler = createHandler({...config, getUser: async () => user});
    assert.equal((await handler(request())).status, 401);
  }
});

test('auth outage does not issue tickets', async () => {
  const handler = createHandler({...config, getUser: async () => {throw Error('unavailable');}});
  assert.equal((await handler(request())).status, 503);
});

test('rejects an oversized body before issuing a ticket', async () => {
  const handler = createHandler({
    ...config, issueTicket: async () => assert.fail('must not issue a ticket'),
  });
  const response = await handler(new Request('https://backend/transcription-session', {
    method: 'POST', headers: {Authorization: 'Bearer user-session'},
    body: JSON.stringify({purpose: 'x'.repeat(16000)}),
  }));
  assert.equal(response.status, 413);
});

test('insecure, malformed and missing backend settings fail closed', async () => {
  for (const serverUrl of ['', 'ws://host/ws/transcribe', 'wss://user:pass@host/ws/transcribe',
      'wss://host/wrong-path', 'wss://host/ws/transcribe?token=secret']) {
    const response = await createHandler({...config, serverUrl})(request());
    assert.equal(response.status, 503);
  }
  assert.equal((await createHandler({...config, signingSecret: ''})(request())).status, 503);
});

test('GET cannot issue a ticket', async () => {
  const response = await createHandler(config)(new Request('https://backend/transcription-session'));
  assert.equal(response.status, 405);
});

test('notes receive the private BART URL and a BART-only ticket', async () => {
  let claims;
  const handler = createHandler({...config, issueTicket: async value => { claims = value; return 'ticket'; }});
  const response = await handler(new Request('https://backend/transcription-session', {
    method: 'POST', headers: {Authorization: 'Bearer user-session'},
    body: JSON.stringify({purpose: 'notes', url: 'https://other.example'}),
  }));
  assert.equal(response.status, 200);
  assert.equal((await response.json()).url, 'https://computer.example.ts.net/bart/summarize');
  assert.equal(claims.aud, 'jm-bart');
  assert.equal(claims.scope, 'summarize');
});
