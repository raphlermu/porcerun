// Porce'run : notifications push (iPhone + Android via Firebase) + relances automatiques
import { createClient } from "npm:@supabase/supabase-js@2";

const sa = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT") ?? "{}");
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

const txt = (b: unknown) => (String(b).startsWith("[img]") ? "📷 Photo" : String(b).slice(0, 180));

// Chiffre de la pastille sur l'icône : notifications reçues depuis la dernière ouverture de l'appli
async function pastilles(ids: string[]) {
  const out = new Map<string, number>();
  try {
    const { data: ps } = await db.from("profiles").select("id,last_seen").in("id", ids);
    const { data: st } = await db.from("app_state").select("key,build,seen_at").in("key", ids.map((i) => `pastille:${i}`));
    const avant = new Map((st ?? []).map((s) => [s.key, s]));
    const now = new Date().toISOString();
    const lignes = [];
    for (const p of ps ?? []) {
      const s = avant.get(`pastille:${p.id}`);
      const suite = s && (!p.last_seen || new Date(s.seen_at).getTime() > new Date(p.last_seen).getTime());
      const n = suite ? (parseInt(s.build) || 0) + 1 : 1;
      out.set(p.id, n);
      lignes.push({ key: `pastille:${p.id}`, build: String(n), seen_at: now, notified: "" });
    }
    if (lignes.length) {
      const { error } = await db.from("app_state").upsert(lignes, { onConflict: "key" });
      if (error) console.log("pastille", error.message);
    }
  } catch (e) {
    console.log("pastille", String(e));
  }
  return out;
}

async function sendTo(userIds: string[], title: string, body: string, data: Record<string, string>) {
  if (userIds.length === 0) return 0;
  const { data: rows, error } = await db.from("push_tokens").select("token,user_id").in("user_id", userIds);
  if (error) console.log("erreur push_tokens", error.message);
  console.log("tokens", userIds.length, rows?.length ?? 0);
  if (!rows?.length) return 0;
  const tok = await accessToken();
  const nb = await pastilles([...new Set(rows.map((r) => r.user_id as string))]);
  let n = 0;
  for (const row of rows) {
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: "POST",
      headers: { Authorization: `Bearer ${tok}`, "Content-Type": "application/json" },
      body: JSON.stringify({ message: {
        token: row.token,
        notification: { title, body },
        data,
        android: { priority: "high", notification: { sound: "default", channel_id: "porcerun", notification_count: 1 } },
        apns: { payload: { aps: { sound: "default", badge: nb.get(row.user_id) ?? 1 } } },
      } }),
    });
    const err = r.ok ? "" : await r.text();
    console.log("FCM", row.user_id, r.status, err);
    if (r.ok) n++;
    else if (r.status === 404 || err.includes("UNREGISTERED")) await db.from("push_tokens").delete().eq("token", row.token);
  }
  return n;
}

async function name(id: string) {
  const { data } = await db.from("profiles").select("prenom,nom").eq("id", id).maybeSingle();
  return data ? `${data.prenom} ${data.nom}`.trim() : "Un coureur";
}

// Heure de Paris : date "AAAA-MM-JJ" et minutes depuis minuit
function parisNow() {
  const f = new Intl.DateTimeFormat("fr-CA", { timeZone: "Europe/Paris", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hour12: false });
  const p = Object.fromEntries(f.formatToParts(new Date()).map((x) => [x.type, x.value]));
  return { date: `${p.year}-${p.month}-${p.day}`, min: (+p.hour % 24) * 60 + +p.minute };
}
function addDays(d: string, n: number) {
  const t = new Date(d + "T12:00:00Z");
  t.setUTCDate(t.getUTCDate() + n);
  return t.toISOString().slice(0, 10);
}
function slotMin(slot: string | null) {
  const m = /(\d{1,2})\s*h\s*(\d{2})?/.exec(slot ?? "");
  return m ? +m[1] * 60 + (m[2] ? +m[2] : 0) : null;
}
function jour(d: string) {
  return new Date(d + "T12:00:00").toLocaleDateString("fr-FR", { weekday: "long", day: "numeric", month: "long" });
}

// Nouvelle version publiée → notification « mise à jour disponible » (Android tout de suite, iPhone 50 min après, le temps qu'Apple la valide)
// Le début du texte se change dans supabase/message-maj.txt, sans remettre la fonction en ligne
async function texteMaj() {
  try {
    const r = await fetch("https://raw.githubusercontent.com/raphlermu/porcerun/main/supabase/message-maj.txt");
    const t = r.ok ? (await r.text()).trim() : "";
    if (t && t.length <= 150) return t;
  } catch (_) { /* texte habituel */ }
  return "🎉 Nouvelle mise à jour disponible !";
}

async function checkUpdates() {
  let sent = 0;
  for (const [plat, file] of [["android", "android-build.txt"], ["ios", "ios-build.txt"]]) {
    try {
      const r = await fetch(`https://github.com/raphlermu/porcerun/releases/download/android-latest/${file}`);
      if (!r.ok) continue;
      const b = (await r.text()).trim();
      if (!b) continue;
      const { data: st } = await db.from("app_state").select("build,seen_at,notified").eq("key", plat).maybeSingle();
      if (!st) {
        await db.from("app_state").insert({ key: plat, build: b, seen_at: new Date().toISOString(), notified: "" });
        continue;
      }
      if (st.build !== b) {
        await db.from("app_state").update({ build: b, seen_at: new Date().toISOString() }).eq("key", plat);
        continue;
      }
      const waited = Date.now() - new Date(st.seen_at).getTime();
      if (st.notified === b || (plat === "ios" && waited < 50 * 60000)) continue;
      const texte = await texteMaj();
      const { data: us } = await db.from("profiles").select("id,platform");
      const ids = (us ?? []).filter((u) => u.platform === plat || (!u.platform && plat === "android")).map((u) => u.id);
      sent += await sendTo(ids, "Porce'run", plat === "ios"
        ? `${texte} Ouvre TestFlight pour l'installer.`
        : `${texte} Ouvre Porce'run pour l'installer.`, { type: "update" });
      await db.from("app_state").update({ notified: b }).eq("key", plat);
    } catch (e) {
      console.log("maj", plat, String(e));
    }
  }
  return sent;
}

// Une fois par semaine (dimanche 18h) : ceux qui n'ont rien remonté depuis 14 jours
async function nudges() {
  const now = parisNow();
  const d = new Date();
  if (d.getUTCDay() !== 0 || now.min < 18 * 60 || now.min >= 18 * 60 + 15) return 0;
  const since = new Date(Date.now() - 14 * 86400000).toISOString();
  const { data: acts } = await db.from("activities").select("user_id").gte("created_at", since);
  const active = new Set((acts ?? []).map((a) => a.user_id));
  const { data: us } = await db.from("profiles").select("id,platform");
  const ids = (us ?? []).filter((u) => !active.has(u.id)).map((u) => u.id);
  return await sendTo(ids, "Porce'run 🏃", "On ne voit pas tes sorties ! Cours avec Porce'run, ou relie ta montre : Profil › Importer depuis Santé (Garmin, Apple Watch, Strava…)", { type: "nudge" });
}

async function relances() {
  const now = parisNow();
  const { data: runs } = await db.from("runs").select("id,run_date,slot,km,level,lieu,organizer,invited_at,reminded_at").gte("run_date", now.date).lte("run_date", addDays(now.date, 2));
  const { data: all } = await db.from("profiles").select("id");
  let sent = 0;
  for (const r of runs ?? []) {
    const start = slotMin(r.slot);
    const { data: regs } = await db.from("registrations").select("user_id").eq("run_id", r.id);
    const inscrits = new Set((regs ?? []).map((x) => x.user_id));
    const lieu = r.lieu ? ` au départ de ${String(r.lieu).split(",")[0]}` : "";
    // Invitation des non-inscrits (dans les 2 jours avant la course, une seule fois)
    if (!r.invited_at && !(r.run_date === now.date && start !== null && start <= now.min)) {
      const ids = (all ?? []).map((x) => x.id).filter((id) => !inscrits.has(id) && id !== r.organizer);
      sent += await sendTo(ids, "🏃 Il reste de la place !", `Course ${jour(r.run_date)} (${r.slot ?? ""})${lieu} · ${r.km} km ${r.level ?? ""}. Tu viens ?`, { type: "newrun", run: r.id });
      await db.from("runs").update({ invited_at: new Date().toISOString() }).eq("id", r.id);
    }
    // Rappel 1 h avant aux inscrits
    if (!r.reminded_at && r.run_date === now.date && start !== null && start - now.min <= 70 && start - now.min > 0) {
      sent += await sendTo([...inscrits], "⏰ Départ dans 1 h", `Course ${r.slot ?? ""}${lieu}. N'oublie pas tes baskets !`, { type: "newrun", run: r.id });
      await db.from("runs").update({ reminded_at: new Date().toISOString() }).eq("id", r.id);
    }
  }
  return sent;
}

// Seuls les webhooks et la tâche planifiée de Supabase peuvent appeler cette fonction
function allowed(req: Request) {
  const auth = req.headers.get("authorization") ?? "";
  const apikey = req.headers.get("apikey") ?? "";
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  let secrets: string[] = [];
  try {
    secrets = Object.values(JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}")) as string[];
  } catch (_) { /* rien */ }
  if (legacy && auth === `Bearer ${legacy}`) return true;
  return secrets.some((k) => k && (apikey === k || auth === `Bearer ${k}`));
}

Deno.serve(async (req) => {
  const ok = allowed(req);
  try {
    const p = await req.json();
    let r = p.record ?? {};
    if (!ok) {
      // Webhook sans clé secrète : on ne fait confiance qu'à la vraie ligne, relue dans la base et toute récente
      if (p.type !== "INSERT" || !["messages", "run_messages", "runs", "profiles", "kudos", "announcements", "comments"].includes(p.table) || !r.id) return new Response("interdit", { status: 401 });
      const { data: row } = await db.from(p.table).select("*").eq("id", r.id).maybeSingle();
      const age = row?.created_at ? Date.now() - new Date(row.created_at).getTime() : 0;
      if (!row || age > 180000) return new Response("interdit", { status: 401 });
      r = row;
    }
    let sent = 0;
    if (p.type === "cron") {
      sent = await relances();
      sent += await checkUpdates();
      sent += await nudges();
    } else if (p.table === "profiles" && p.type === "INSERT") {
      const { data: ad } = await db.from("profiles").select("id").eq("admin", true);
      sent = await sendTo((ad ?? []).map((x) => x.id).filter((id) => id !== r.id), "👋 Nouveau membre", `${r.prenom ?? ""} ${r.nom ?? ""}`.trim() + " vient de rejoindre Porce'run !", { type: "member" });
    } else if (p.table === "kudos" && p.type === "INSERT") {
      const { data: act } = await db.from("activities").select("user_id,km").eq("id", r.activity_id).maybeSingle();
      if (act && act.user_id !== r.user_id) sent = await sendTo([act.user_id], "👏 Bravo !", `${await name(r.user_id)} a aimé ta sortie de ${Number(act.km).toFixed(1).replace(".", ",")} km`, { type: "kudos" });
    } else if (p.table === "announcements" && p.type === "INSERT") {
      const { data: au } = await db.from("profiles").select("admin").eq("id", r.user_id).maybeSingle();
      if (au?.admin) {
        const { data: all } = await db.from("profiles").select("id");
        sent = await sendTo((all ?? []).map((x) => x.id).filter((id) => id !== r.user_id), r.title ? `📣 ${r.title}` : "📣 Porce'run", txt(r.body), { type: "news" });
      }
    } else if (p.table === "comments" && p.type === "INSERT") {
      const { data: act } = await db.from("activities").select("user_id").eq("id", r.activity_id).maybeSingle();
      if (act && act.user_id !== r.user_id) sent = await sendTo([act.user_id], `💬 ${await name(r.user_id)} a commenté ta sortie`, txt(r.body), { type: "kudos" });
    } else if (p.table === "messages") {
      sent = await sendTo([r.to_id], await name(r.from_id), txt(r.body), { type: "dm", sender: String(r.from_id) });
    } else if (p.table === "run_messages") {
      const { data: regs } = await db.from("registrations").select("user_id").eq("run_id", r.run_id);
      const ids = (regs ?? []).map((x) => x.user_id).filter((id) => id !== r.user_id);
      sent = await sendTo(ids, `${await name(r.user_id)} · discussion de la course`, txt(r.body), { type: "run", run: r.run_id });
    } else if (p.table === "runs" && p.type === "INSERT") {
      const { data: all } = await db.from("profiles").select("id");
      const ids = (all ?? []).map((x) => x.id).filter((id) => id !== r.organizer);
      const lieu = r.lieu ? ` au départ de ${String(r.lieu).split(",")[0]}` : "";
      sent = await sendTo(ids, r.event ? `🎉 Événement : ${r.event}` : "Nouvelle course à Porcelette 🏃", `${await name(r.organizer)} propose ${r.km} km ${jour(r.run_date)} (${r.slot ?? ""})${lieu}`, { type: "newrun", run: r.id });
      if (r.run_date <= addDays(parisNow().date, 2)) await db.from("runs").update({ invited_at: new Date().toISOString() }).eq("id", r.id);
    }
    return new Response(JSON.stringify({ sent }), { headers: { "Content-Type": "application/json" } });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), { status: 500 });
  }
});
