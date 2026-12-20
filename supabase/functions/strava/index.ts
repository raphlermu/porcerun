// Porce'run : import des sorties depuis Strava (statut, lien de connexion, synchronisation)
import { createClient } from "npm:@supabase/supabase-js@2";

function adminKey() {
  try {
    const k = Object.values(JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}")) as string[];
    if (k.length && k[0]) return k[0];
  } catch (_) { /* rien */ }
  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
}
const db = createClient(Deno.env.get("SUPABASE_URL")!, adminKey(), { auth: { persistSession: false } });
const cors = { "access-control-allow-origin": "*", "access-control-allow-headers": "authorization, x-client-info, apikey, content-type" };
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...cors, "content-type": "application/json" } });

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

const clientId = () => Deno.env.get("STRAVA_CLIENT_ID") ?? "";
const configured = () => !!clientId() && !!Deno.env.get("STRAVA_CLIENT_SECRET") && !!Deno.env.get("STRAVA_STATE_SECRET");

async function accessToken(uid: string): Promise<string | null> {
  const { data } = await db.from("strava_tokens").select("*").eq("user_id", uid).maybeSingle();
  if (!data) return null;
  if (data.expires_at > Math.floor(Date.now() / 1000) + 120) return data.access_token;
  const r = await fetch("https://www.strava.com/oauth/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: clientId(),
      client_secret: Deno.env.get("STRAVA_CLIENT_SECRET") ?? "",
      grant_type: "refresh_token",
      refresh_token: data.refresh_token,
    }),
  });
  if (!r.ok) return null;
  const t = await r.json();
  await db.from("strava_tokens").update({ access_token: t.access_token, refresh_token: t.refresh_token, expires_at: t.expires_at, updated_at: new Date().toISOString() }).eq("user_id", uid);
  return t.access_token;
}

const api = (path: string, token: string) => fetch("https://www.strava.com/api/v3" + path, { headers: { Authorization: "Bearer " + token } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const jwt = (req.headers.get("Authorization") ?? "").replace("Bearer ", "");
  const { data: u } = await db.auth.getUser(jwt);
  const uid = u?.user?.id;
  if (!uid) return json({ error: "non connecté" }, 401);
  let body: Record<string, unknown> = {};
  try { body = await req.json(); } catch (_) { /* corps vide */ }
  const action = body.action as string;

  if (action === "status") {
    if (!configured()) return json({ configured: false, connected: false });
    const { data } = await db.from("strava_tokens").select("user_id").eq("user_id", uid).maybeSingle();
    return json({ configured: true, connected: !!data });
  }
  if (!configured()) return json({ error: "Strava n'est pas encore configuré" }, 503);

  if (action === "start") {
    const ts = String(Date.now());
    const state = `${uid}.${ts}.${await sign(`${uid}.${ts}`)}`;
    const redirect = `${Deno.env.get("SUPABASE_URL")}/functions/v1/strava-callback`;
    const url = "https://www.strava.com/oauth/authorize?" + new URLSearchParams({
      client_id: clientId(), redirect_uri: redirect, response_type: "code", approval_prompt: "auto", scope: "read,activity:read_all", state,
    });
    return json({ url });
  }

  if (action === "sync") {
    const token = await accessToken(uid);
    if (!token) return json({ error: "Strava n'est pas connecté" }, 401);
    const days = Math.min(Number(body.days ?? 60), 120);
    const after = Math.floor(Date.now() / 1000) - days * 86400;
    const lr = await api(`/athlete/activities?after=${after}&per_page=60`, token);
    if (lr.status === 429) return json({ error: "Trop de demandes à Strava, réessaie dans un quart d'heure" }, 429);
    if (!lr.ok) return json({ error: "Strava a répondu " + lr.status }, 502);
    const list = (await lr.json()) as any[];
    const kept = list
      .filter((a) => ["Run", "TrailRun", "VirtualRun", "Walk", "Hike"].includes(a.sport_type ?? a.type))
      .filter((a) => (a.distance ?? 0) >= 500 && (a.moving_time ?? 0) >= 60)
      .sort((a, b) => (a.start_date < b.start_date ? 1 : -1))
      .slice(0, 20); // limite de requêtes Strava : 2 appels par sortie
    const rows: Record<string, unknown>[] = [];
    for (const a of kept) {
      const start = new Date(a.start_date).getTime();
      const secs = Number(a.elapsed_time ?? a.moving_time);
      const row: Record<string, unknown> = {
        km: Math.round((a.distance / 1000) * 100) / 100,
        seconds: Number(a.moving_time),
        created_at: new Date(start + secs * 1000).toISOString(),
        ext_id: "strava:" + a.id,
        source: "strava",
      };
      if (["Walk", "Hike"].includes(a.sport_type ?? a.type)) row.sport = "marche";
      if (a.average_heartrate) row.bpm = Math.round(a.average_heartrate);
      if (a.max_heartrate) row.bpm_max = Math.round(a.max_heartrate);
      if (a.total_elevation_gain > 0) row.elev = Math.round(a.total_elevation_gain);
      if (a.average_cadence) row.steps = Math.round(a.average_cadence * 2 * (Number(a.moving_time) / 60)); // Strava compte les foulées d'un pied
      try {
        const dr = await api(`/activities/${a.id}`, token);
        if (dr.ok) {
          const d = await dr.json();
          if (d.calories > 0) row.kcal = Math.round(d.calories);
        }
        const sr = await api(`/activities/${a.id}/streams?keys=latlng,altitude,time&key_by_type=true`, token);
        if (sr.ok) {
          const s = await sr.json();
          const ll: number[][] = s.latlng?.data ?? [];
          const alt: number[] = s.altitude?.data ?? [];
          const tm: number[] = s.time?.data ?? [];
          if (ll.length > 1) {
            const step = Math.max(1, Math.ceil(ll.length / 600));
            const trace: number[][] = [];
            for (let i = 0; i < ll.length; i += step) {
              trace.push([Number(ll[i][0].toFixed(5)), Number(ll[i][1].toFixed(5)), Math.round(alt[i] ?? 0), Math.round(tm[i] ?? 0)]);
            }
            row.trace = trace;
          }
        }
      } catch (_) { /* on garde au moins les chiffres de base */ }
      rows.push(row);
    }
    return json({ rows, total: list.length });
  }

  if (action === "disconnect") {
    const token = await accessToken(uid);
    if (token) {
      try {
        await fetch("https://www.strava.com/oauth/deauthorize", { method: "POST", headers: { Authorization: "Bearer " + token } });
      } catch (_) { /* on supprime quand même nos jetons */ }
    }
    await db.from("strava_tokens").delete().eq("user_id", uid);
    return json({ ok: true });
  }
  return json({ error: "action inconnue" }, 400);
});
