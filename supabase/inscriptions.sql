-- Porce'run : prévenir les inscrits quand une nouvelle personne s'inscrit à la sortie (peut être relancé sans risque)
-- Un petit mot arrive dans la discussion de la sortie ; la notification part toute seule, comme pour un message.
create or replace function public.annonce_inscription() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  s public.runs;
  mot constant text := '👋 vient de s''inscrire à la sortie';
begin
  select * into s from public.runs where id = new.run_id;
  if s.id is null or s.organizer = new.user_id or s.run_date < (now() at time zone 'Europe/Paris')::date then return new; end if;
  -- une seule fois par personne, même si elle se désinscrit puis revient
  if exists (select 1 from public.run_messages m where m.run_id = new.run_id and m.user_id = new.user_id and m.body = mot) then return new; end if;
  insert into public.run_messages (run_id, user_id, body) values (new.run_id, new.user_id, mot);
  return new;
exception when others then
  return new; -- l'inscription passe toujours, même si le mot échoue
end $$;
revoke all on function public.annonce_inscription() from public, anon, authenticated;
drop trigger if exists annonce_inscription on public.registrations;
create trigger annonce_inscription after insert on public.registrations for each row execute function public.annonce_inscription();

select 'C''est bon, les inscrits seront prévenus' as resultat;
