// Porce'run : envoie une notification push (iPhone + Android via Firebase) à chaque nouveau message ou nouvelle course
import { createClient } from "npm:@supabase/supabase-js@2";

const sa = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT") ?? "{}");
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

function b64url(data: ArrayBuffer | string) {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

let cached: { token: string; exp: number } | null = null;
async function accessToken() {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.exp > now + 60) return cached.token;
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(JSON.stringify({ iss: sa.client_email, scope: "https://www.googleapis.com/auth/firebase.messaging", aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600 }));
  const pem = (sa.private_key as string).replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claim}`));
  const jwt = `${header}.${claim}.${b64url(sig)}`;
  const r = await fetch("https://oauth2.googleapis.com/token", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=${jwt}` });
  const j = await r.json();
  cached = { token: j.access_token, exp: now + (j.expires_in ?? 3600) };
  return cached.token;
}

async function sendTo(userIds: string[], title: string, body: string, data: Record<string, string>) {
  if (userIds.length === 0) return 0;
  const { data: rows } = await db.from("push_tokens").select("token,user_id").in("user_id", userIds);
  if (!rows?.length) return 0;
  const tok = await accessToken();
  let n = 0;
  for (const row of rows) {
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: "POST",
      headers: { Authorization: `Bearer ${tok}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token: row.token,
          notification: { title, body },
          data,
          android: { priority: "high", notification: { sound: "default", channel_id: "porcerun" } },
          apns: { payload: { aps: { sound: "default", badge: 1 } } },
        },
      }),
    });
    if (r.ok) n++;
    else if (r.status === 404 || r.status === 400) await db.from("push_tokens").delete().eq("token", row.token);
  }
  return n;
}

async function name(id: string) {
  const { data } = await db.from("profiles").select("prenom,nom").eq("id", id).maybeSingle();
  return data ? `${data.prenom} ${data.nom}`.trim() : "Un coureur";
}

Deno.serve(async (req) => {
  try {
    const p = await req.json();
    const r = p.record ?? {};
    let sent = 0;
    if (p.table === "messages") {
      sent = await sendTo([r.to_id], await name(r.from_id), String(r.body).slice(0, 180), { type: "dm", from: r.from_id });
    } else if (p.table === "run_messages") {
      const { data: regs } = await db.from("registrations").select("user_id").eq("run_id", r.run_id);
      const ids = (regs ?? []).map((x) => x.user_id).filter((id) => id !== r.user_id);
      sent = await sendTo(ids, `${await name(r.user_id)} · discussion de la course`, String(r.body).slice(0, 180), { type: "run", run: r.run_id });
    } else if (p.table === "runs" && p.type === "INSERT") {
      const { data: all } = await db.from("profiles").select("id");
      const ids = (all ?? []).map((x) => x.id).filter((id) => id !== r.organizer);
      const d = new Date(r.run_date + "T12:00:00");
      const jour = d.toLocaleDateString("fr-FR", { weekday: "long", day: "numeric", month: "long" });
      sent = await sendTo(ids, "Nouvelle course à Porcelette 🏃", `${await name(r.organizer)} propose ${r.km} km le ${jour} (${r.slot ?? ""})`, { type: "newrun", run: r.id });
    }
    return new Response(JSON.stringify({ sent }), { headers: { "Content-Type": "application/json" } });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), { status: 500 });
  }
});
