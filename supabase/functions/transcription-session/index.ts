import { SignJWT } from 'npm:jose@6.1.0';
import { createHandler } from './handler.mjs';

const signingSecret = Deno.env.get('WHISPER_TICKET_SECRET') ?? '';
const key = new TextEncoder().encode(signingSecret);
Deno.serve(createHandler({
  serverUrl: Deno.env.get('WHISPER_WS_URL') ?? '',
  signingSecret,
  // Verify with Supabase Auth; never trust a decoded-but-unverified JWT.
  getUser: async (authorization: string) => {
    const response = await fetch(`${Deno.env.get('SUPABASE_URL')}/auth/v1/user`, {
      headers: {Authorization: authorization, apikey: Deno.env.get('SUPABASE_ANON_KEY')!},
      signal: AbortSignal.timeout(8000),
    });
    if (response.status === 401 || response.status === 403) return null;
    if (!response.ok) throw new Error('Authentication unavailable');
    return await response.json();
  },
  issueTicket: async (claims: Record<string, unknown>) =>
    await new SignJWT(claims).setProtectedHeader({alg: 'HS256', typ: 'JWT'}).sign(key),
}));
