import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const encoder = new TextEncoder();

function base64url(bytes: Uint8Array) {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-")
    .replace(/\//g, "_").replace(/=+$/, "");
}

async function matchesSecret(provided: string, expected: string) {
  const [actual, wanted] = await Promise.all(
    [provided, expected].map(async (value) =>
      new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value)))
    ),
  );
  let difference = 0;
  for (let i = 0; i < wanted.length; i++) difference |= wanted[i] ^ actual[i];
  return difference === 0;
}

type ServiceAccount = { project_id: string; client_email: string; private_key: string };

async function accessToken(account: ServiceAccount) {
  const tokenUrl = "https://oauth2.googleapis.com/token";
  const issueTime = Math.floor(Date.now() / 1000);
  const encode = (value: object) => base64url(encoder.encode(JSON.stringify(value)));
  const assertion = [
    encode({ alg: "RS256", typ: "JWT" }),
    encode({
      iss: account.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: tokenUrl,
      iat: issueTime,
      exp: issueTime + 3600,
    }),
  ].join(".");
  const pem = account.private_key.replace(/-----[^-]+-----|\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(pem), (char) => char.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, encoder.encode(assertion));
  const response = await fetch(tokenUrl, {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: assertion + "." + base64url(new Uint8Array(signature)),
    }),
  });
  if (!response.ok) throw new Error("Google OAuth denied the service account");
  const { access_token } = await response.json();
  if (typeof access_token !== "string") throw new Error("Google OAuth returned no access token");
  return access_token;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const secret = Deno.env.get("ANNOUNCEMENT_WEBHOOK_SECRET");
  if (!secret || secret.length < 32 ||
      !await matchesSecret(req.headers.get("x-announcement-secret") ?? "", secret)) {
    return new Response("Unauthorized", { status: 401 });
  }
  const payload = await req.json().catch(() => null);
  if (payload?.type !== "INSERT" || payload.schema !== "public" ||
      (payload.table !== "notification" && payload.table !== "app_announcements")) {
    return new Response("Invalid announcement event", { status: 400 });
  }
  const item = payload.record;
  if (typeof item?.id !== "string" || !/^[0-9a-f-]{36}$/i.test(item.id) ||
      typeof item.title !== "string" || !item.title.trim() ||
      typeof item.body !== "string" || !item.body.trim()) {
    return new Response("Invalid announcement", { status: 400 });
  }
  const rawAccount = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!rawAccount) return new Response("Push is not configured", { status: 503 });

  try {
    const account = JSON.parse(rawAccount) as ServiceAccount;
    if (!/^[a-z0-9-]+$/.test(account.project_id)) throw new Error("Invalid Firebase project");
    const preview = (text: string, length: number) =>
      Array.from(text.trim().replace(/\s+/gu, " ")).slice(0, length).join("");
    const response = await fetch(
      `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
      {
        method: "POST",
        headers: {
          authorization: `Bearer ${await accessToken(account)}`,
          "content-type": "application/json",
        },
        body: JSON.stringify({
          message: {
            topic: "app_announcements",
            data: { id: item.id, title: preview(item.title, 120), body: preview(item.body, 220) },
            android: { priority: "HIGH", ttl: "86400s" },
          },
        }),
      },
    );
    if (!response.ok) throw new Error(`FCM returned HTTP ${response.status}`);
    return new Response(null, { status: 204 });
  } catch (error) {
    console.error(error instanceof Error ? error.message : "Announcement delivery failed");
    return new Response("Announcement push failed", { status: 502 });
  }
});
