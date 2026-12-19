-- Porce'run : calories et foulées des sorties importées depuis la montre
-- À exécuter une fois dans Supabase > SQL Editor. Peut être relancé sans risque.
alter table public.activities add column if not exists kcal integer;
alter table public.activities add column if not exists steps integer;
