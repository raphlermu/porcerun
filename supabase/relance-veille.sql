-- Porce'run : la veille d'une sortie à 18 h, relancer ceux qui ne sont pas inscrits
-- À exécuter une fois dans Supabase > SQL Editor. Le script peut être relancé sans risque.
-- Principe : on efface la marque « invitation envoyée » ; la tâche habituelle renvoie alors « Il reste de la place ! » aux non-inscrits.

create extension if not exists pg_cron;

create or replace function public.relance_veille(quand timestamptz default now()) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  ici timestamp := quand at time zone 'Europe/Paris';
  n integer;
begin
  if extract(hour from ici) <> 18 then return 0; end if;
  update public.runs r set invited_at = null
  where r.run_date = ici::date + 1
    and r.invited_at is not null
    -- annoncée il y a moins de 4 h : pas deux notifications de suite
    and r.invited_at < quand - interval '4 hours'
    and r.status is null; -- ni annulée, ni reportée
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.relance_veille(timestamptz) from public, anon, authenticated;

-- 16 h et 17 h UTC : l'une des deux est 18 h à Paris, été comme hiver
select cron.schedule('relance-veille', '0 16,17 * * *', 'select public.relance_veille()');

-- Contrôle : la tâche habituelle (celle qui appelle « push ») doit apparaître aussi
select jobname, schedule, active,
  case when jobname = 'relance-veille' then 'relance la veille à 18 h'
       when command ilike '%push%' then 'envoie les notifications' else 'autre tâche' end as role
from cron.job order by jobname;
