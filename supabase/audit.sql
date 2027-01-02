-- Porce'run : contrôle de sécurité. Ce script LIT seulement les réglages, il ne change rien et n'affiche aucune donnée de membre.
-- À exécuter dans Supabase > SQL Editor.
with t as (
  select c.oid, c.relname, c.relrowsecurity as rls from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p')
)
select * from (
  select case when rls then '4. protégée' else '1. DANGER : table sans protection' end as niveau, relname::text as quoi,
    coalesce((select string_agg(p.policyname || ' [' || p.cmd || ' ' || array_to_string(p.roles, ',') || '] lit: ' || coalesce(p.qual, '-') || ' écrit: ' || coalesce(p.with_check, '-'), E'\n' order by p.cmd, p.policyname)
      from pg_policies p where p.schemaname = 'public' and p.tablename = t.relname), 'aucune règle') as detail
  from t
  union all
  select '2. ouvert sans compte', relname::text, 'droits : ' || concat_ws(', ', case when has_table_privilege('anon', oid, 'select') then 'lire' end, case when has_table_privilege('anon', oid, 'insert') then 'ajouter' end, case when has_table_privilege('anon', oid, 'update') then 'modifier' end, case when has_table_privilege('anon', oid, 'delete') then 'supprimer' end)
  from t where has_table_privilege('anon', oid, 'select') or has_table_privilege('anon', oid, 'insert') or has_table_privilege('anon', oid, 'update') or has_table_privilege('anon', oid, 'delete')
  union all
  select case when public then '3. fichiers visibles avec le lien' else '4. protégée' end, 'espace ' || id, 'taille max : ' || coalesce(file_size_limit::text, 'aucune') from storage.buckets
  union all
  select '4. fichiers', policyname::text, cmd || ' ' || array_to_string(roles, ',') || ' lit: ' || coalesce(qual, '-') || ' écrit: ' || coalesce(with_check, '-') from pg_policies where schemaname = 'storage'
  union all
  select '3. fonction à droits élevés', p.proname::text, 'sans compte : ' || has_function_privilege('anon', p.oid, 'execute') || ', membre : ' || has_function_privilege('authenticated', p.oid, 'execute')
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef
) x order by niveau, quoi;
