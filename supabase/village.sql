-- Porce'run : signalements éphémères du village (boue, verglas, arbre tombé, chasse…)
-- À exécuter dans Supabase > SQL Editor. Le script peut être relancé sans risque.

create table if not exists public.hazards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  kind text not null,
  note text,
  lat double precision not null,
  lon double precision not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '48 hours'
);

alter table public.hazards enable row level security;

drop policy if exists "hazards_select" on public.hazards;
create policy "hazards_select" on public.hazards
  for select to authenticated using (expires_at > now());

drop policy if exists "hazards_insert_own" on public.hazards;
create policy "hazards_insert_own" on public.hazards
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "hazards_delete_own_or_admin" on public.hazards;
create policy "hazards_delete_own_or_admin" on public.hazards
  for delete to authenticated
  using (user_id = auth.uid() or exists (select 1 from public.profiles a where a.id = auth.uid() and a.admin));

revoke all on public.hazards from anon;
