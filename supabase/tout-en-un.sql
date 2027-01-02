-- Porce'run : tous les scripts restants en un seul (relance de la veille, défi, sécurité, stores, alerte de place)
-- À copier EN ENTIER dans Supabase > SQL Editor, puis Run. Peut être relancé sans risque, même si une partie a déjà été faite.

-- ################ relance-veille.sql ################
-- Porce'run : la veille d'une sortie à 18 h, relancer ceux qui ne sont pas inscrits
-- À exécuter une fois dans Supabase > SQL Editor. Le script peut être relancé sans risque.
-- Principe : on efface la marque « invitation envoyée » ; la tâche habituelle renvoie alors « Il reste de la place ! » aux non-inscrits.

create extension if not exists pg_cron;

create or replace function public.relance_veille(quand timestamptz default now()) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  ici timestamp := quand at time zone 'Europe/Paris';
  n integer;
begin
  if extract(hour from ici) <> 18 then return 0; end if;
  update public.runs r set invited_at = null
  where r.run_date = ici::date + 1
    and r.invited_at is not null
    -- annoncée il y a moins de 4 h : pas deux notifications de suite
    and r.invited_at < quand - interval '4 hours'
    and r.status is null; -- ni annulée, ni reportée
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.relance_veille(timestamptz) from public, anon, authenticated;

-- 16 h et 17 h UTC : l'une des deux est 18 h à Paris, été comme hiver
select cron.schedule('relance-veille', '0 16,17 * * *', 'select public.relance_veille()');

-- Contrôle : la tâche habituelle (celle qui appelle « push ») doit apparaître aussi
select jobname, schedule, active,
  case when jobname = 'relance-veille' then 'relance la veille à 18 h'
       when command ilike '%push%' then 'envoie les notifications' else 'autre tâche' end as role
from cron.job order by jobname;

-- ################ defi.sql ################
-- Porce'run : km des coureurs sans l'appli, ajoutés au défi du village par un admin
-- À exécuter une fois dans Supabase > SQL Editor. Le script peut être relancé sans risque.

create table if not exists public.defi_ajouts (
  id uuid primary key default gen_random_uuid(),
  prenom text not null check (char_length(btrim(prenom)) between 1 and 40),
  km numeric(5,2) not null check (km > 0 and km <= 100),
  le date not null check (le >= date '2027-01-01'),
  user_id uuid references public.profiles (id) on delete set null, -- relié ensuite à un membre
  created_at timestamptz not null default now()
);

alter table public.defi_ajouts enable row level security;
revoke all on public.defi_ajouts from anon, authenticated;
grant select, insert, update, delete on public.defi_ajouts to authenticated;

-- Les membres lisent ; seul un admin ajoute, relie ou supprime
drop policy if exists "defi_ajouts_select" on public.defi_ajouts;
create policy "defi_ajouts_select" on public.defi_ajouts for select to authenticated using (true);
drop policy if exists "defi_ajouts_admin" on public.defi_ajouts;
create policy "defi_ajouts_admin" on public.defi_ajouts for all to authenticated
  using (exists (select 1 from public.profiles a where a.id = auth.uid() and a.admin))
  with check (exists (select 1 from public.profiles a where a.id = auth.uid() and a.admin));

-- ################ securite-2.sql ################
-- Porce'run : sécurité avant l'App Store (adresses, sorties privées, messages, blocage, signalements, règlement)
-- À exécuter une fois dans Supabase > SQL Editor. Le script peut être relancé sans risque, et aucun tracé n'est perdu.

-- 1. Départ et arrivée des sorties : coupés dans ce que les autres peuvent lire ------------------------------
-- Le tracé complet reste dans une table que seul son auteur peut ouvrir.

alter table public.activities add column if not exists private boolean;
alter table public.activities add column if not exists show_ends boolean not null default false;
alter table public.activities add column if not exists trace_coupee boolean not null default false;

create table if not exists public.traces_privees (
  activity_id text primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  trace jsonb not null
);
alter table public.traces_privees enable row level security;
revoke all on public.traces_privees from anon, authenticated;
grant select on public.traces_privees to authenticated;
drop policy if exists "traces_privees_select_own" on public.traces_privees;
create policy "traces_privees_select_own" on public.traces_privees for select to authenticated using (user_id = auth.uid());

-- Même calcul que l'appli : 200 m de chaque côté, un tiers du tracé au plus
create or replace function public.coupe_trace(t jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  la float8[]; lo float8[]; cum float8[] := array[0::float8];
  n int; i int; a int := 1; b int; total float8; m float8;
begin
  if t is null or jsonb_typeof(t) <> 'array' or jsonb_array_length(t) < 4 then return null; end if;
  select array_agg((e.v ->> 0)::float8 order by e.k), array_agg((e.v ->> 1)::float8 order by e.k) into la, lo
    from jsonb_array_elements(t) with ordinality e(v, k);
  n := array_length(la, 1);
  for i in 2..n loop
    cum := cum || (cum[i - 1] + public.metres(la[i - 1], lo[i - 1], la[i], lo[i]));
  end loop;
  total := cum[n];
  if total <= 0 then return null; end if;
  m := least(200, total / 3);
  while a < n and cum[a] < total / 3 and (cum[a] < m or public.metres(la[1], lo[1], la[a], lo[a]) < m) loop a := a + 1; end loop;
  b := n;
  while b > a and total - cum[b] < total / 3 and (total - cum[b] < m or public.metres(la[n], lo[n], la[b], lo[b]) < m) loop b := b - 1; end loop;
  if b - a < 1 then return null; end if;
  return (select jsonb_agg(e.v order by e.k) from jsonb_array_elements(t) with ordinality e(v, k) where e.k between a and b);
end $$;
create or replace function public.metres(a1 float8, o1 float8, a2 float8, o2 float8) returns float8
language sql immutable set search_path = '' as $$
  select 12742000 * asin(least(1, sqrt(sin(radians(a2 - a1) / 2) ^ 2 + cos(radians(a1)) * cos(radians(a2)) * sin(radians(o2 - o1) / 2) ^ 2)))
$$;

create or replace function public.range_trace() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  complet jsonb := to_jsonb(new.trace);
  garde jsonb;
begin
  if pg_trigger_depth() > 1 then return null; end if; -- notre propre mise à jour
  if tg_op = 'UPDATE' and to_jsonb(new.trace) is not distinct from to_jsonb(old.trace) then
    if new.show_ends is not distinct from old.show_ends and new.trace_coupee then return null; end if;
    select p.trace into garde from public.traces_privees p where p.activity_id = new.id::text;
    complet := coalesce(garde, complet);
  end if;
  if complet is null or jsonb_typeof(complet) <> 'array' then
    delete from public.traces_privees p where p.activity_id = new.id::text;
    return null;
  end if;
  insert into public.traces_privees (activity_id, user_id, trace) values (new.id::text, new.user_id, complet)
    on conflict (activity_id) do update set trace = excluded.trace, user_id = excluded.user_id;
  if new.show_ends then
    update public.activities a set trace = complet, trace_coupee = true where a.id = new.id;
  else
    update public.activities a set trace = public.coupe_trace(complet), trace_coupee = true where a.id = new.id;
  end if;
  return null;
end $$;
create or replace function public.oublie_trace() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.traces_privees p where p.activity_id = old.id::text;
  return null;
end $$;
revoke all on function public.range_trace(), public.oublie_trace() from public, anon, authenticated;

drop trigger if exists range_trace_ajout on public.activities;
create trigger range_trace_ajout after insert on public.activities for each row when (new.trace is not null) execute function public.range_trace();
drop trigger if exists range_trace_modif on public.activities;
create trigger range_trace_modif after update of trace, show_ends, trace_coupee on public.activities for each row execute function public.range_trace();
drop trigger if exists oublie_trace on public.activities;
create trigger oublie_trace after delete on public.activities for each row execute function public.oublie_trace();

-- Les sorties déjà enregistrées passent par le même chemin
update public.activities set trace = trace where trace is not null and not trace_coupee;

-- 2. Règles ajoutées PAR-DESSUS celles qui existent : elles ne peuvent que restreindre -------------------------

create table if not exists public.blocages (
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  bloque uuid not null references public.profiles (id) on delete cascade,
  le timestamptz not null default now(),
  primary key (user_id, bloque),
  check (user_id <> bloque)
);
alter table public.blocages enable row level security;
revoke all on public.blocages from anon, authenticated;
grant select, insert, delete on public.blocages to authenticated;
drop policy if exists "blocages_own" on public.blocages;
create policy "blocages_own" on public.blocages for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- « cette personne m'a-t-elle bloqué ? » : répond oui ou non, sans montrer la liste
create or replace function public.m_a_bloque(qui uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.blocages b where b.user_id = qui and b.bloque = auth.uid())
$$;
revoke all on function public.m_a_bloque(uuid) from public, anon;
grant execute on function public.m_a_bloque(uuid) to authenticated;

drop policy if exists "activities_privees" on public.activities;
create policy "activities_privees" on public.activities as restrictive for select to public
  using (private is not true or user_id = auth.uid());
drop policy if exists "messages_lire_les_siens" on public.messages;
create policy "messages_lire_les_siens" on public.messages as restrictive for select to public
  using (from_id = auth.uid() or to_id = auth.uid());
drop policy if exists "messages_ecrire_en_son_nom" on public.messages;
create policy "messages_ecrire_en_son_nom" on public.messages as restrictive for insert to public
  with check (from_id = auth.uid() and not public.m_a_bloque(to_id));

-- 3. Signalements : un message prévient l'organisateur ------------------------------------------------------

create table if not exists public.signalements (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  vise uuid references public.profiles (id) on delete set null,
  genre text not null check (genre in ('membre', 'publication', 'commentaire', 'message', 'sortie')),
  cible text check (char_length(cible) <= 80),
  motif text not null check (char_length(btrim(motif)) between 1 and 500),
  extrait text check (char_length(extrait) <= 300),
  created_at timestamptz not null default now()
);
alter table public.signalements enable row level security;
revoke all on public.signalements from anon, authenticated;
grant select on public.signalements to authenticated;
grant insert (vise, genre, cible, motif, extrait) on public.signalements to authenticated;
drop policy if exists "signalements_insert_own" on public.signalements;
create policy "signalements_insert_own" on public.signalements for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "signalements_select" on public.signalements;
create policy "signalements_select" on public.signalements for select to authenticated
  using (user_id = auth.uid() or exists (select 1 from public.profiles a where a.id = auth.uid() and a.admin));

create or replace function public.annonce_signalement() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  qui uuid;
  nom text;
begin
  if (select count(*) from public.signalements s where s.user_id = new.user_id and s.created_at > now() - interval '1 day') > 20 then
    raise exception 'Trop de signalements aujourd''hui';
  end if;
  select a.id into qui from public.profiles a where a.admin order by a.id limit 1;
  select btrim(coalesce(p.prenom, '') || ' ' || coalesce(p.nom, '')) into nom from public.profiles p where p.id = new.vise;
  if qui is not null and qui <> new.user_id then
    insert into public.messages (from_id, to_id, body) values (new.user_id, qui,
      '🚩 Signalement (' || new.genre || coalesce(' de ' || nom, '') || ') : ' || new.motif || coalesce(E'\n« ' || new.extrait || ' »', ''));
  end if;
  return null;
end $$;
revoke all on function public.annonce_signalement() from public, anon, authenticated;
drop trigger if exists annonce_signalement on public.signalements;
create trigger annonce_signalement after insert on public.signalements for each row execute function public.annonce_signalement();

-- 4. Qui a accepté le règlement, et quand ------------------------------------------------------------------

create table if not exists public.reglement_accepte (
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  version int not null,
  le timestamptz not null default now(),
  primary key (user_id, version)
);
alter table public.reglement_accepte enable row level security;
revoke all on public.reglement_accepte from anon, authenticated;
grant select on public.reglement_accepte to authenticated;
grant insert (version) on public.reglement_accepte to authenticated;
drop policy if exists "reglement_own_select" on public.reglement_accepte;
create policy "reglement_own_select" on public.reglement_accepte for select to authenticated using (user_id = auth.uid());
drop policy if exists "reglement_own_insert" on public.reglement_accepte;
create policy "reglement_own_insert" on public.reglement_accepte for insert to authenticated with check (user_id = auth.uid());

-- 5. Anciens âges et téléphones encore lisibles dans les profils : rangés dans la table privée, puis effacés ----

do $$
declare
  c text;
begin
  for c in select column_name from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name in ('age', 'telephone') loop
    execute format('alter table public.profiles alter column %I drop not null', c);
    execute format('insert into public.profile_private (id, %1$I) select id, %1$I from public.profiles where %1$I is not null on conflict (id) do update set %1$I = coalesce(public.profile_private.%1$I, excluded.%1$I)', c);
    execute format('update public.profiles set %1$I = null where %1$I is not null', c);
  end loop;
end $$;

-- Résultat : une capture de ce tableau me suffit
select c.relname::text as table_controlee, case when c.relrowsecurity then 'protégée' else 'DANGER : protection à activer' end as etat,
  case when c.relname = 'activities' then (select count(*) filter (where trace_coupee) || ' tracés protégés, ' || count(*) filter (where trace is not null and not trace_coupee) || ' restants' from public.activities) end as detail
from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' order by c.relrowsecurity, c.relname;

-- ################ stores.sql ################
-- Porce'run : ce que demandent les stores. Peut être relancé sans risque.
-- 1. Filtre automatique des insultes et propos haineux
-- Les mots interdits sont remplacés par *** avant l'enregistrement ; le reste du message passe normalement.
create or replace function public.filtre_texte(t text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(t,
    '\m(encul[ée]s?|encul[ée]es?|fils de pute|fdp|ntm|nique ta m[èe]re|niquer?|putes?|salopes?|connards?|connasses?|b[âa]tards?|p[ée]dales?|p[ée]d[ée]s?|tapettes?|tarlouzes?|gouines?|n[èe]gres?|n[ée]gresses?|bougnoules?|bicots?|youpins?|chinetoques?|tafioles?|mongols?|mongoliens?|suce[- ]moi|va te pendre|suicide[- ]toi|porno|pornos)\M',
    '***', 'gi')
$$;

create or replace function public.filtre_body() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.body := public.filtre_texte(new.body);
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['posts', 'comments', 'messages', 'run_messages'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists filtre_body on public.%I', t);
      execute format('create trigger filtre_body before insert or update of body on public.%I for each row execute function public.filtre_body()', t);
    end if;
  end loop;
end $$;

create or replace function public.filtre_question() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.question := public.filtre_texte(new.question);
  new.choix := (public.filtre_texte(to_jsonb(new) ->> 'choix'))::jsonb;
  return new;
end $$;
do $$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'polls' and column_name = 'choix' and data_type = 'jsonb') then
    drop trigger if exists filtre_question on public.polls;
    create trigger filtre_question before insert or update on public.polls for each row execute function public.filtre_question();
  end if;
end $$;

-- 2. Chacun peut effacer ses propres photos (utilisé quand on supprime son compte)
drop policy if exists "fichiers_voir_les_siens" on storage.objects;
create policy "fichiers_voir_les_siens" on storage.objects for select to authenticated
  using (bucket_id in ('chat', 'avatars') and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "fichiers_effacer_les_siens" on storage.objects;
create policy "fichiers_effacer_les_siens" on storage.objects for delete to authenticated
  using (bucket_id in ('chat', 'avatars') and (storage.foldername(name))[1] = auth.uid()::text);

select 'C''est bon, le filtre et l''effacement des photos sont actifs' as resultat;

-- ################ alerte-place.sql ################
-- Porce'run : prévenir l'organisateur quand la place gratuite se remplit (80 %, puis 95 %). Peut être relancé sans risque.
-- Une vérification par jour. Le message arrive dans Messages, avec une notification, comme un message normal.
create extension if not exists pg_cron;

create table if not exists public.alertes_place (quoi text primary key, palier integer not null default 0);
alter table public.alertes_place enable row level security;
revoke all on public.alertes_place from anon, authenticated;

-- Limites de l'offre gratuite de Supabase : à changer ici si l'offre change
create or replace function public.place_utilisee() returns table (quoi text, mo numeric, limite integer, pourcent numeric)
language sql stable security definer set search_path = '' as $$
  select x.quoi, round(x.octets / 1048576.0, 1), x.limite, round(x.octets / 1048576.0 / x.limite * 100, 1)
  from (
    select 'Photos et vidéos' as quoi, coalesce(sum((o.metadata ->> 'size')::bigint), 0)::numeric as octets, 1024 as limite from storage.objects o
    union all
    select 'Base de données', pg_catalog.pg_database_size(current_database())::numeric, 500
  ) x
$$;
revoke all on function public.place_utilisee() from public, anon, authenticated;

create or replace function public.ecris_organisateur(mot text) returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  insert into public.messages (from_id, to_id, body)
  select a.id, a.id, mot from public.profiles a
  where a.admin and (a.prenom ilike 'rapha%' or not exists (select 1 from public.profiles b where b.admin and b.prenom ilike 'rapha%'));
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.ecris_organisateur(text) from public, anon, authenticated;

create or replace function public.verifie_place() returns integer
language plpgsql security definer set search_path = '' as $$
declare
  r record;
  avant integer;
  p integer;
  n integer := 0;
begin
  for r in select * from public.place_utilisee() loop
    p := case when r.pourcent >= 95 then 95 when r.pourcent >= 80 then 80 else 0 end;
    select a.palier into avant from public.alertes_place a where a.quoi = r.quoi;
    avant := coalesce(avant, 0);
    if p > avant then
      if public.ecris_organisateur('⚠️ Place du serveur : ' || r.quoi || ' à ' || replace(r.pourcent::text, '.', ',') || ' % ('
        || round(r.mo) || ' Mo sur ' || r.limite || '). Il est temps de faire du ménage.') = 0 then continue; end if;
      n := n + 1;
    elsif p < avant and r.pourcent >= avant - 5 then
      continue; -- juste sous le seuil : on attend une vraie baisse avant de réarmer
    end if;
    insert into public.alertes_place (quoi, palier) values (r.quoi, p) on conflict (quoi) do update set palier = excluded.palier;
  end loop;
  return n;
end $$;
revoke all on function public.verifie_place() from public, anon, authenticated;

select cron.schedule('alerte-place', '7 9 * * *', 'select public.verifie_place()');

-- Message d'essai : la notification doit arriver tout de suite
select public.ecris_organisateur('✅ Alerte activée. ' || string_agg(quoi || ' : ' || replace(pourcent::text, '.', ',') || ' %', ', ') || '. Je te préviens à 80 %.') from public.place_utilisee();

select quoi, mo, limite as limite_mo, pourcent from public.place_utilisee();

-- ################ Résultat : tout doit être à « oui » ################
select v.etape, case when v.ok then 'oui' else 'NON' end as fait from (values
  ('1. Relance la veille à 18 h', exists (select 1 from cron.job where jobname = 'relance-veille')),
  ('2. Défi : coureurs sans l''appli', to_regclass('public.defi_ajouts') is not null),
  ('3. Tracés protégés', not exists (select 1 from public.activities where trace is not null and not trace_coupee)),
  ('4. Signaler et bloquer', to_regclass('public.signalements') is not null and to_regclass('public.blocages') is not null),
  ('5. Filtre des insultes', exists (select 1 from pg_trigger where tgname = 'filtre_body')),
  ('6. Alerte à 80 %', exists (select 1 from cron.job where jobname = 'alerte-place'))
) v(etape, ok) order by 1;
