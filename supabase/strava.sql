-- Porce'run : connexion Strava (jetons gardés côté serveur, jamais lisibles depuis l'appli)
-- À exécuter une fois dans Supabase > SQL Editor. Peut être relancé sans risque.
create table if not exists public.strava_tokens (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  athlete_id bigint,
  access_token text not null,
  refresh_token text not null,
  expires_at bigint not null,
  updated_at timestamptz not null default now()
);

alter table public.strava_tokens enable row level security;
-- volontairement aucune règle : seules les fonctions serveur (clé service) y accèdent
revoke all on public.strava_tokens from anon, authenticated;
