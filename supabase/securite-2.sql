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
