-- Porce'run : sécurité (lot 5)
-- À exécuter une fois dans Supabase > SQL Editor. Le script peut être relancé sans risque.
-- L'appli fonctionne avant et après : tant que la table profile_private n'existe pas,
-- elle continue d'utiliser les colonnes age / telephone de profiles.

-- 1. Infos privées (âge, téléphone) dans une table à part, lisible par leur propriétaire seulement ----

create table if not exists public.profile_private (
  id uuid primary key references public.profiles (id) on delete cascade,
  age integer,
  telephone text,
  updated_at timestamptz not null default now()
);

alter table public.profile_private enable row level security;

drop policy if exists "profile_private_select_own" on public.profile_private;
create policy "profile_private_select_own" on public.profile_private
  for select to authenticated using (id = auth.uid());

drop policy if exists "profile_private_insert_own" on public.profile_private;
create policy "profile_private_insert_own" on public.profile_private
  for insert to authenticated with check (id = auth.uid());

drop policy if exists "profile_private_update_own" on public.profile_private;
create policy "profile_private_update_own" on public.profile_private
  for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "profile_private_delete_own" on public.profile_private;
create policy "profile_private_delete_own" on public.profile_private
  for delete to authenticated using (id = auth.uid());

revoke all on public.profile_private from anon;

-- Reprise des données existantes
insert into public.profile_private (id, age, telephone)
select id, age, telephone from public.profiles
where age is not null or telephone is not null
on conflict (id) do nothing;

-- 2. Personne ne peut se donner le rôle admin ---------------------------------------------------------
-- (le SQL Editor et la clé service restent libres de le faire : auth.uid() y est nul)

create or replace function public.protect_admin_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.admin is distinct from old.admin and auth.uid() is not null
     and not exists (select 1 from public.profiles where id = auth.uid() and admin) then
    new.admin := old.admin;
  end if;
  return new;
end $$;

drop trigger if exists protect_admin_update on public.profiles;
create trigger protect_admin_update before update on public.profiles
  for each row execute function public.protect_admin_update();

create or replace function public.protect_admin_insert() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null
     and not exists (select 1 from public.profiles where id = auth.uid() and admin) then
    new.admin := false;
  end if;
  return new;
end $$;

drop trigger if exists protect_admin_insert on public.profiles;
create trigger protect_admin_insert before insert on public.profiles
  for each row execute function public.protect_admin_insert();

-- 3. Suppression de son propre compte (bouton « Supprimer mon compte » de l'appli) -----------------------

create or replace function public.delete_my_account() returns void
language plpgsql security definer set search_path = public, auth as $$
declare
  uid uuid := auth.uid();
  pair text[];
begin
  if uid is null then
    raise exception 'Non connecté';
  end if;
  -- données liées à l'utilisateur (une table ou colonne absente est simplement ignorée)
  foreach pair slice 1 in array array[
    ['activities', 'user_id'], ['registrations', 'user_id'], ['live_positions', 'user_id'],
    ['push_tokens', 'user_id'], ['kudos', 'user_id'], ['comments', 'user_id'],
    ['run_messages', 'user_id'], ['messages', 'from_id'], ['messages', 'to_id'],
    ['parcours_votes', 'user_id']
  ] loop
    begin
      execute format('delete from public.%I where %I = $1', pair[1], pair[2]) using uid;
    exception when undefined_table or undefined_column then
      null;
    end;
  end loop;
  delete from public.profile_private where id = uid;
  delete from public.profiles where id = uid;
  delete from auth.users where id = uid;
end $$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

-- 4. Plus tard, quand tout le monde a mis l'appli à jour : retirer les anciennes colonnes publiques -----
-- (décommente puis exécute ; les anciennes versions de l'appli ne pourront plus enregistrer âge/téléphone)
-- alter table public.profiles drop column if exists age;
-- alter table public.profiles drop column if exists telephone;

-- Vérification : les règles actuelles de la table profiles
-- select policyname, cmd, roles, qual, with_check from pg_policies where tablename = 'profiles';

-- 3. L'admin (et lui seul) peut lire âge et téléphone de tous : contrôle fait par la base, pas par l'appli ----

drop policy if exists "profile_private_select_admin" on public.profile_private;
create policy "profile_private_select_admin" on public.profile_private
  for select to authenticated
  using (exists (select 1 from public.profiles a where a.id = auth.uid() and a.admin));

-- 4. Floutage : l'auteur d'une sortie peut choisir de montrer son départ (flou par défaut) --------------

alter table public.activities add column if not exists show_ends boolean not null default false;

-- 5. Chacun peut supprimer ses propres sorties (bouton corbeille sur la page d'une sortie) ------------------

drop policy if exists "activities_delete_own" on public.activities;
create policy "activities_delete_own" on public.activities
  for delete to authenticated using (user_id = auth.uid());
