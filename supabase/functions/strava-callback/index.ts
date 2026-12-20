// Porce'run : retour de Strava après autorisation (à déployer SANS vérification JWT : Strava n'envoie pas de jeton)
import { createClient } from "npm:@supabase/supabase-js@2";

function adminKey() {
  try {
    const k = Object.values(JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}")) as string[];
    if (k.length && k[0]) return k[0];
  } catch (_) { /* rien */ }
  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
}
const db = createClient(Deno.env.get("SUPABASE_URL")!, adminKey(), { auth: { persistSession: false } });

function b64url(data: ArrayBuffer | string) {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
async function sign(payload: string) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(Deno.env.get("STRAVA_STATE_SECRET") ?? ""), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return b64url(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(payload)));
}
const text = (m: string, status = 200) => new Response(m, { status, headers: { "content-type": "text/plain; charset=utf-8" } });

Deno.serve(async (req) => {
  const u = new URL(req.url);
  const code = u.searchParams.get("code");
  const state = u.searchParams.get("state") ?? "";
  if (u.searchParams.get("error")) return text("Autorisation refusée sur Strava. Tu peux fermer cette page et réessayer dans Porce'run.");
  if (!code) return text("Lien invalide.", 400);

  // state = idUtilisateur.horodatage.signature
  const [uid, ts, sig] = state.split(".");
  if (!uid || !ts || !sig || sig !== await sign(`${uid}.${ts}`) || Date.now() - Number(ts) > 15 * 60 * 1000) {
    return text("Lien expiré. Retourne dans Porce'run et relance la connexion à Strava.", 400);
  }

  const r = await fetch("https://www.strava.com/oauth/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: Deno.env.get("STRAVA_CLIENT_ID") ?? "",
      client_secret: Deno.env.get("STRAVA_CLIENT_SECRET") ?? "",
      code,
      grant_type: "authorization_code",
    }),
  });
  if (!r.ok) return text("Strava a refusé la connexion (" + r.status + "). Réessaie dans Porce'run.", 502);
  const t = await r.json();
  const { error } = await db.from("strava_tokens").upsert({
    user_id: uid,
    athlete_id: t.athlete?.id ?? null,
    access_token: t.access_token,
    refresh_token: t.refresh_token,
    expires_at: t.expires_at,
    updated_at: new Date().toISOString(),
  });
  if (error) return text("Connexion enregistrée impossible : " + error.message, 500);
  return text("Strava est connecté ✅\nTu peux fermer cette page et retourner dans Porce'run.");
});
