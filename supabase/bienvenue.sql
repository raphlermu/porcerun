-- Porce'run : prévenir le groupe quand quelqu'un enregistre sa toute première course (peut être relancé sans risque)
create table if not exists public.premieres (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  le timestamptz not null default now()
);
alter table public.premieres enable row level security;
revoke all on public.premieres from anon, authenticated;
-- ceux qui ont déjà couru avec l'appli ne sont pas annoncés
insert into public.premieres (user_id)
  select distinct a.user_id from public.activities a join public.profiles p on p.id = a.user_id on conflict do nothing;

create or replace function public.annonce_premiere() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  qui uuid;
  nom text;
  nouveau uuid;
begin
  if coalesce(new.km, 0) < 1 or coalesce(to_jsonb(new) ->> 'sport', '') = 'marche' then return new; end if;
  insert into public.premieres (user_id) values (new.user_id) on conflict do nothing returning user_id into nouveau;
  if nouveau is null then return new; end if; -- déjà annoncé
  select btrim(p.prenom) into nom from public.profiles p where p.id = new.user_id;
  select a.id into qui from public.profiles a where a.admin order by a.id limit 1;
  if qui is not null and nom <> '' then
    insert into public.announcements (user_id, title, body)
    values (qui, '🌟 Première course de ' || nom,
      'Bienvenue ' || nom || ', et bravo pour tes ' || replace(round(new.km::numeric, 1)::text, '.', ',') || ' km ! Un petit mot d''encouragement dans les Actus ?');
  end if;
  return new;
exception when others then
  return new; -- la course est enregistrée même si l'annonce échoue
end $$;
revoke all on function public.annonce_premiere() from public, anon, authenticated;
drop trigger if exists annonce_premiere on public.activities;
create trigger annonce_premiere after insert on public.activities for each row execute function public.annonce_premiere();

select 'C''est bon, les nouveaux seront accueillis' as resultat;
