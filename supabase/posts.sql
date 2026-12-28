-- Porce'run : publications libres dans le fil (texte, photos, vidéos)
-- À exécuter une fois dans Supabase > SQL Editor. Le script peut être relancé sans risque.

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  body text not null default '' check (char_length(body) <= 1000),
  media jsonb not null default '[]'::jsonb,
  run_label text,
  created_at timestamptz not null default now()
);
create index if not exists posts_created_at_idx on public.posts (created_at desc);
alter table public.posts enable row level security;

drop policy if exists "posts_select" on public.posts;
create policy "posts_select" on public.posts for select to authenticated using (true);
drop policy if exists "posts_insert_own" on public.posts;
create policy "posts_insert_own" on public.posts for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "posts_delete_own_or_admin" on public.posts;
create policy "posts_delete_own_or_admin" on public.posts for delete to authenticated
  using (user_id = auth.uid() or exists (select 1 from public.profiles a where a.id = auth.uid() and a.admin));

create table if not exists public.post_likes (
  post_id uuid not null references public.posts (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  primary key (post_id, user_id)
);
alter table public.post_likes enable row level security;
drop policy if exists "post_likes_select" on public.post_likes;
create policy "post_likes_select" on public.post_likes for select to authenticated using (true);
drop policy if exists "post_likes_insert_own" on public.post_likes;
create policy "post_likes_insert_own" on public.post_likes for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "post_likes_delete_own" on public.post_likes;
create policy "post_likes_delete_own" on public.post_likes for delete to authenticated using (user_id = auth.uid());

revoke all on public.posts, public.post_likes from anon;
grant select, insert, delete on public.posts, public.post_likes to authenticated;

-- Espace de rangement des photos et vidéos (50 Mo maximum par fichier)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('posts', 'posts', true, 52428800, array['image/*', 'video/*'])
on conflict (id) do update set public = true, file_size_limit = 52428800, allowed_mime_types = array['image/*', 'video/*'];

drop policy if exists "posts_files_insert_own" on storage.objects;
create policy "posts_files_insert_own" on storage.objects for insert to authenticated
  with check (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "posts_files_select" on storage.objects;
create policy "posts_files_select" on storage.objects for select to authenticated using (bucket_id = 'posts');
drop policy if exists "posts_files_delete" on storage.objects;
create policy "posts_files_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'posts' and ((storage.foldername(name))[1] = auth.uid()::text
    or exists (select 1 from public.profiles a where a.id = auth.uid() and a.admin)));

-- « Je pars » : heure d'arrivée au départ d'une sortie (jamais la position), visible par les inscrits seulement
create table if not exists public.run_eta (
  run_id text not null,
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  eta timestamptz not null,
  mode text not null default 'pied',
  updated_at timestamptz not null default now(),
  primary key (run_id, user_id)
);
alter table public.run_eta enable row level security;
drop policy if exists "run_eta_select_inscrits" on public.run_eta;
create policy "run_eta_select_inscrits" on public.run_eta for select to authenticated
  using (user_id = auth.uid() or exists (select 1 from public.registrations g where g.run_id::text = run_eta.run_id and g.user_id = auth.uid()));
drop policy if exists "run_eta_insert_own" on public.run_eta;
create policy "run_eta_insert_own" on public.run_eta for insert to authenticated
  with check (user_id = auth.uid() and exists (select 1 from public.registrations g where g.run_id::text = run_eta.run_id and g.user_id = auth.uid()));
drop policy if exists "run_eta_update_own" on public.run_eta;
create policy "run_eta_update_own" on public.run_eta for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "run_eta_delete_own" on public.run_eta;
create policy "run_eta_delete_own" on public.run_eta for delete to authenticated using (user_id = auth.uid());
revoke all on public.run_eta from anon;
grant select, insert, update, delete on public.run_eta to authenticated;

select 'C''est bon, tout est activé' as resultat;
