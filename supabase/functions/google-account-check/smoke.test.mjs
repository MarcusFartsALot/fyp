// Read-only deployment checks. Uses only the public anon key already in the app.
// Run explicitly: node --test supabase/functions/google-account-check/smoke.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const config = readFileSync(new URL('../../../lib/config/app_config.dart', import.meta.url), 'utf8');
const baseUrl = config.match(/supabaseUrl\s*=\s*'([^']+)'/)[1];
const anonKey = config.match(/supabaseAnonKey\s*=\s*'([^']+)'/)[1];
const headers = {'Content-Type': 'application/json', apikey: anonKey, Authorization: `Bearer ${anonKey}`};
const endpoint = `${baseUrl}/functions/v1/google-account-check`;

test('deployed handler rejects a missing Google token', async () => {
  const response = await fetch(endpoint, {method: 'POST', headers, body: '{}'});
  assert.equal(response.status, 400);
  assert.deepEqual(await response.json(), {code: 'invalid_request'});
});

test('deployed handler rejects a forged Google token', async () => {
  const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
  const forged = `${encode({alg: 'RS256', kid: 'synthetic-key'})}.${encode({
    sub: 'synthetic-subject', email: 'synthetic@example.invalid', email_verified: true,
    iss: 'https://accounts.google.com', exp: Math.floor(Date.now() / 1000) + 300,
    iat: Math.floor(Date.now() / 1000),
    aud: '661066219736-3b164j2ke6qh247leqqrhklsiefg7pkf.apps.googleusercontent.com',
  })}.Zm9yZ2Vk`;
  const response = await fetch(endpoint, {method: 'POST', headers, body: JSON.stringify({id_token: forged})});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), {code: 'invalid_google_token'});
  assert.equal(response.headers.get('cache-control'), 'no-store');
});

test('anonymous callers cannot bypass Google verification through the SQL RPC', async () => {
  const response = await fetch(`${baseUrl}/rest/v1/rpc/jm_google_account_state`, {
    method: 'POST', headers,
    body: JSON.stringify({google_subject: 'synthetic-subject', google_email: 'synthetic@example.invalid'}),
  });
  assert.equal(response.status, 401);
  const body = await response.json();
  assert.equal(body.code, '42501');
});
