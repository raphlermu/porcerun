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
