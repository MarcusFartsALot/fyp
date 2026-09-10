const headers = {
  'Content-Type': 'application/json',
  'Cache-Control': 'no-store',
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
export function createHandler({verifyGoogleToken, lookupAccount}) {
  return async (request) => {
    const reply = (status, body) => new Response(JSON.stringify(body), {status, headers});
    if (request.method === 'OPTIONS') return new Response(null, {status: 204, headers});
    if (request.method !== 'POST') return reply(405, {code: 'method_not_allowed'});
    let body;
    try {
      const text = await request.text();
      if (text.length > 16000) return reply(413, {code: 'invalid_request'});
      body = JSON.parse(text);
    } catch { return reply(400, {code: 'invalid_request'}); }
    if (typeof body?.id_token !== 'string' || !body.id_token || body.id_token.length > 12000) {
      return reply(400, {code: 'invalid_request'});
    }
    let claims;
    try { claims = await verifyGoogleToken(body.id_token); }
    catch { return reply(401, {code: 'invalid_google_token'}); }
    if (typeof claims.sub !== 'string' || !claims.sub ||
        typeof claims.email !== 'string' || claims.email_verified !== true) {
      return reply(401, {code: 'invalid_google_token'});
    }
    try {
      // Use verified claims only, never an email/subject provided by the caller.
      const state = await lookupAccount(claims.sub, claims.email);
      if (typeof state?.linked !== 'boolean' || typeof state?.email_account !== 'boolean') {
        throw new Error('Invalid account lookup result');
      }
      return reply(200, state);
    } catch { return reply(503, {code: 'account_check_unavailable'}); }
  };
}
