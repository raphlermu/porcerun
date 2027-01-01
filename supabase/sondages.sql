-- Porce'run : sondages envoyés à tout le monde, et réparation de « avec qui tu as couru »
-- À exécuter une fois dans Supabase > SQL Editor. Le script peut être relancé sans risque.

create table if not exists public.polls (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  question text not null check (char_length(btrim(question)) between 3 and 200),
  choix jsonb not null check (jsonb_typeof(choix) = 'array' and jsonb_array_length(choix) between 2 and 6),
  plusieurs boolean not null default false,
  bienvenue boolean not null default true,
  fin timestamptz not null,
  created_at timestamptz not null default now()
);
create table if not exists public.poll_votes (
  poll_id uuid not null references public.polls (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  choix int not null,
  primary key (poll_id, user_id, choix)
);
-- dernier envoi de chacun : supprimer un sondage ne permet pas d'en renvoyer un aussitôt
create table if not exists public.poll_envois (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  le timestamptz not null default now()
);
alter table public.poll_envois enable row level security;
revoke all on public.poll_envois from anon, authenticated;
alter table public.polls enable row level security;
alter table public.poll_votes enable row level security;
revoke all on public.polls, public.poll_votes from anon, authenticated;
grant select, delete on public.polls to authenticated;
grant insert (question, choix, plusieurs, bienvenue, fin) on public.polls to authenticated;
grant select on public.poll_votes to authenticated;

drop policy if exists "polls_select" on public.polls;
create policy "polls_select" on public.polls for select to authenticated using (true);
drop policy if exists "polls_insert_own" on public.polls;
create policy "polls_insert_own" on public.polls for insert to authenticated
  with check (user_id = auth.uid() and fin > now() and fin < now() + interval '31 days');
drop policy if exists "polls_delete_own_or_admin" on public.polls;
create policy "polls_delete_own_or_admin" on public.polls for delete to authenticated
  using (user_id = auth.uid() or exists (select 1 from public.profiles a where a.id = auth.uid() and a.admin));
drop policy if exists "poll_votes_select" on public.poll_votes;
create policy "poll_votes_select" on public.poll_votes for select to authenticated using (true);

-- Un membre : un sondage par jour au maximum (les admins : sans limite), car chacun envoie une notification à tous
create or replace function public.poll_limite() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtext(new.user_id::text));
  if not exists (select 1 from public.profiles a where a.id = new.user_id and a.admin)
     and exists (select 1 from public.poll_envois e where e.user_id = new.user_id and e.le > now() - interval '24 hours') then
    raise exception 'un_par_jour';
  end if;
  insert into public.poll_envois (user_id) values (new.user_id) on conflict (user_id) do update set le = now();
  return new;
end $$;
drop trigger if exists poll_limite on public.polls;
create trigger poll_limite before insert on public.polls for each row execute function public.poll_limite();

-- Notification à tout le monde : passe par les annonces, qui savent déjà prévenir tous les membres
create or replace function public.poll_annonce() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  qui uuid;
  nom text;
begin
  select a.id into qui from public.profiles a where a.admin order by (a.id = new.user_id) desc, a.id limit 1;
  select p.prenom into nom from public.profiles p where p.id = new.user_id;
  if qui is not null then
    insert into public.announcements (user_id, title, body)
    values (qui, '📊 Sondage de ' || coalesce(nom, 'Porce''run'), btrim(new.question) || ' Vote dans les Actus !');
  end if;
  return new;
exception when others then
  return new; -- le sondage est publié même si l'annonce échoue
end $$;
drop trigger if exists poll_annonce on public.polls;
create trigger poll_annonce after insert on public.polls for each row execute function public.poll_annonce();

-- Voter ou changer son vote ; une liste vide retire le vote
create or replace function public.voter(sondage uuid, reponses int[]) returns void
language plpgsql security definer set search_path = '' as $$
declare
  p public.polls;
begin
  if auth.uid() is null then raise exception 'non_connecte'; end if;
  select * into p from public.polls where id = sondage for share;
  if p.id is null then raise exception 'introuvable'; end if;
  if p.fin <= now() then raise exception 'termine'; end if;
  if not p.plusieurs and coalesce(array_length(reponses, 1), 0) > 1 then raise exception 'une_seule'; end if;
  if exists (select 1 from unnest(reponses) c where c is null or c < 0 or c >= jsonb_array_length(p.choix)) then raise exception 'choix'; end if;
  delete from public.poll_votes where poll_id = sondage and user_id = auth.uid();
  insert into public.poll_votes (poll_id, user_id, choix) select distinct sondage, auth.uid(), c from unnest(reponses) c;
end $$;
revoke all on function public.voter(uuid, int[]) from public, anon;
grant execute on function public.voter(uuid, int[]) to authenticated;
revoke all on function public.poll_limite(), public.poll_annonce() from public, anon, authenticated;

-- Texte et photo d'une sortie (« avec qui tu as couru », « Partager ma sortie ») -------------------------
alter table public.activities add column if not exists note text;
alter table public.activities add column if not exists photo text;

-- Chacun modifie le texte et la photo de SES sorties, et rien d'autre
create or replace function public.modifier_sortie(sortie text, texte text, image text default null, avec_image boolean default false) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or char_length(coalesce(texte, '')) > 1000 then return false; end if;
  update public.activities set note = nullif(btrim(texte), ''), photo = case when avec_image then image else photo end
    where id::text = sortie and user_id = auth.uid();
  return found;
end $$;
revoke all on function public.modifier_sortie(text, text, text, boolean) from public, anon;
grant execute on function public.modifier_sortie(text, text, text, boolean) to authenticated;

notify pgrst, 'reload schema';

select 'C''est bon, sondages activés et sorties modifiables' as resultat;
