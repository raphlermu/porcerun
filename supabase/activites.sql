-- Porce'run : pouvoir modifier SES sorties (texte, photo, vidéo, battements) et SES publications
-- À exécuter dans Supabase > SQL Editor. Le script peut être relancé sans risque.
do $$
declare
  c text;
begin
  -- on n'ouvre la modification que si la table est bien protégée ligne par ligne
  if not (select relrowsecurity from pg_class where oid = 'public.activities'::regclass)
     or not (select relrowsecurity from pg_class where oid = 'public.posts'::regclass) then
    return;
  end if;

  drop policy if exists "activities_update_own" on public.activities;
  create policy "activities_update_own" on public.activities
    for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
  for c in
    select column_name from information_schema.columns
    where table_schema = 'public' and table_name = 'activities'
      and column_name in ('note', 'photo', 'trace', 'elev', 'bpm', 'bpm_max', 'kcal', 'steps', 'show_ends', 'private')
  loop
    execute format('grant update (%I) on public.activities to authenticated', c);
  end loop;

  drop policy if exists "posts_update_own" on public.posts;
  create policy "posts_update_own" on public.posts
    for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
  grant update (body, media) on public.posts to authenticated;
end $$;

-- Résultat : à envoyer en capture si ça ne marche toujours pas
select
  case when (select relrowsecurity from pg_class where oid = 'public.activities'::regclass)
        and (select relrowsecurity from pg_class where oid = 'public.posts'::regclass)
       then 'C''est bon, tu peux publier' else 'Pas appliqué : table non protégée' end as resultat,
  (select string_agg(column_name, ', ') from information_schema.columns where table_schema = 'public' and table_name = 'activities' and column_name in ('note', 'photo')) as colonnes,
  (select string_agg(tgname, ', ') from pg_trigger where tgrelid = 'public.activities'::regclass and not tgisinternal) as automatismes;
