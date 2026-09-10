import { createRemoteJWKSet, jwtVerify } from 'npm:jose@6.1.0';
import { createHandler } from './handler.mjs';

const googleKeys = createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs'));
const audience = '661066219736-3b164j2ke6qh247leqqrhklsiefg7pkf.apps.googleusercontent.com';

Deno.serve(createHandler({
  verifyGoogleToken: async (token: string) => {
    const {payload} = await jwtVerify(token, googleKeys, {
      issuer: ['https://accounts.google.com', 'accounts.google.com'],
      audience, algorithms: ['RS256'], requiredClaims: ['exp', 'iat', 'sub'],
    });
    return payload;
  },
  lookupAccount: async (subject: string, email: string) => {
    const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const response = await fetch(`${Deno.env.get('SUPABASE_URL')}/rest/v1/rpc/jm_google_account_state`, {
      method: 'POST',
      headers: {'Content-Type': 'application/json', apikey: key, Authorization: `Bearer ${key}`},
      body: JSON.stringify({google_subject: subject, google_email: email}),
    });
    if (!response.ok) throw new Error('Account check unavailable');
    return await response.json();
  },
}));
