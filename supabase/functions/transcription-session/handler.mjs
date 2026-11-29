import {readBoundedJson, RequestBodyTooLarge} from '../_shared/request-json.mjs';

const headers = {
  'Content-Type': 'application/json',
  'Cache-Control': 'no-store',
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

// The client cannot choose a destination or supply the ticket's user identity.
export function createHandler({getUser, issueTicket, serverUrl, signingSecret, now = () => Math.floor(Date.now() / 1000)}) {
  return async (request) => {
    const reply = (status, body) => new Response(JSON.stringify(body), {status, headers});
    if (request.method === 'OPTIONS') return new Response(null, {status: 204, headers});
    if (request.method !== 'POST') return reply(405, {code: 'method_not_allowed'});
    const authorization = request.headers.get('Authorization') ?? '';
    if (!/^Bearer \S{1,12000}$/.test(authorization)) return reply(401, {code: 'sign_in_required'});
    let user;
    try { user = await getUser(authorization); }
    catch { return reply(503, {code: 'authentication_unavailable'}); }
    if (!user?.id || user.is_anonymous === true) return reply(401, {code: 'sign_in_required'});
    try {
      const url = new URL(serverUrl);
      if (url.protocol !== 'wss:' || !url.hostname || url.username || url.password ||
          url.search || url.hash || url.pathname !== '/ws/transcribe' || signingSecret.length < 32) {
        throw new Error('Invalid backend configuration');
      }
      let purpose;
      try {
        purpose = (await readBoundedJson(request, 16000))?.purpose;
      } catch (error) {
        return reply(error instanceof RequestBodyTooLarge ? 413 : 400, {code: 'invalid_request'});
      }
      const notes = purpose === 'notes';
      if (notes) {
        url.protocol = 'https:';
        url.pathname = '/bart/summarize';
      }
      const issuedAt = now();
      const expiresAt = issuedAt + 60;
      const token = await issueTicket({
        sub: user.id, iss: 'jm-transcription-session', aud: notes ? 'jm-bart' : 'jm-whisper',
        scope: notes ? 'summarize' : 'transcribe', iat: issuedAt, exp: expiresAt, jti: crypto.randomUUID(),
      });
      return reply(200, {url: url.toString(), token, expires_at: expiresAt});
    } catch { return reply(503, {code: 'transcription_not_configured'}); }
  };
}
