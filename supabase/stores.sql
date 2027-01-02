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
