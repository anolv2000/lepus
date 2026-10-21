// LEPUS 2 — Envoi par Firebase Cloud Messaging (API HTTP v1), sans dépendance externe.
// Le compte de service Firebase (JSON) est fourni par le secret FCM_SERVICE_ACCOUNT.

export interface CompteService {
  project_id: string;
  client_email: string;
  private_key: string;
  token_uri?: string;
}

export interface Message {
  titre: string;
  corps: string;
  donnees: Record<string, unknown>;
}

export interface ResultatEnvoi {
  ok: boolean;
  jetonInvalide: boolean;
  erreur?: string;
}

type Fetch = typeof fetch;

function base64url(octets: Uint8Array | string): string {
  const b = typeof octets === "string" ? new TextEncoder().encode(octets) : octets;
  let s = "";
  for (const c of b) s += String.fromCharCode(c);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemVersOctets(pem: string): ArrayBuffer {
  const b64 = pem.replace(/-----[^-]+-----/g, "").replace(/\\n/g, "").replace(/\s+/g, "");
  const bin = atob(b64);
  const octets = new Uint8Array(new ArrayBuffer(bin.length));
  for (let i = 0; i < bin.length; i++) octets[i] = bin.charCodeAt(i);
  return octets.buffer;
}

/** Jeton d'accès OAuth 2 (valable 1 h) obtenu en signant un JWT avec la clé du compte de service. */
export async function jetonAcces(compte: CompteService, f: Fetch = fetch, maintenant = Date.now()): Promise<string> {
  const iat = Math.floor(maintenant / 1000);
  const entete = base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const charge = base64url(JSON.stringify({
    iss: compte.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: compte.token_uri ?? "https://oauth2.googleapis.com/token",
    iat,
    exp: iat + 3600,
  }));
  const cle = await crypto.subtle.importKey(
    "pkcs8", pemVersOctets(compte.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", cle, new TextEncoder().encode(`${entete}.${charge}`)),
  );
  const rep = await f(compte.token_uri ?? "https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${entete}.${charge}.${base64url(signature)}`,
    }),
  });
  const corps = await rep.json();
  if (!rep.ok || !corps.access_token) {
    throw new Error(`Authentification Firebase refusée : ${corps.error_description ?? corps.error ?? rep.status}`);
  }
  return corps.access_token;
}

/** Corps du message FCM (les données doivent être des chaînes). */
export function messageFcm(jeton: string, m: Message) {
  const data: Record<string, string> = {};
  for (const [k, v] of Object.entries(m.donnees ?? {})) {
    if (v !== null && v !== undefined) data[k] = typeof v === "string" ? v : JSON.stringify(v);
  }
  return {
    message: {
      token: jeton,
      notification: { title: m.titre, body: m.corps },
      data,
      android: { priority: "HIGH", notification: { channel_id: "lepus", sound: "default" } },
      apns: { payload: { aps: { sound: "default" } } },
    },
  };
}

/** Envoie un message à un appareil. Un jeton périmé ou inconnu est signalé pour être désactivé. */
export async function envoyerFcm(compte: CompteService, acces: string, jeton: string, m: Message,
                                 f: Fetch = fetch): Promise<ResultatEnvoi> {
  const rep = await f(`https://fcm.googleapis.com/v1/projects/${compte.project_id}/messages:send`, {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${acces}` },
    body: JSON.stringify(messageFcm(jeton, m)),
  });
  if (rep.ok) return { ok: true, jetonInvalide: false };
  let detail: { error?: { status?: string; message?: string; details?: { errorCode?: string }[] } } = {};
  try { detail = await rep.json(); } catch { /* corps non JSON */ }
  const code = detail.error?.details?.find((x) => x.errorCode)?.errorCode ?? detail.error?.status ?? `HTTP ${rep.status}`;
  const jetonInvalide = code === "UNREGISTERED" || rep.status === 404 ||
    (code === "INVALID_ARGUMENT" && /registration token/i.test(detail.error?.message ?? ""));
  return { ok: false, jetonInvalide, erreur: code };
}
