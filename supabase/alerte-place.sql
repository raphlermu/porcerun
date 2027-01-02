-- Porce'run : prévenir l'organisateur quand la place gratuite se remplit (80 %, puis 95 %). Peut être relancé sans risque.
-- Une vérification par jour. Le message arrive dans Messages, avec une notification, comme un message normal.
create extension if not exists pg_cron;

create table if not exists public.alertes_place (quoi text primary key, palier integer not null default 0);
alter table public.alertes_place enable row level security;
revoke all on public.alertes_place from anon, authenticated;

-- Limites de l'offre gratuite de Supabase : à changer ici si l'offre change
create or replace function public.place_utilisee() returns table (quoi text, mo numeric, limite integer, pourcent numeric)
language sql stable security definer set search_path = '' as $$
  select x.quoi, round(x.octets / 1048576.0, 1), x.limite, round(x.octets / 1048576.0 / x.limite * 100, 1)
  from (
    select 'Photos et vidéos' as quoi, coalesce(sum((o.metadata ->> 'size')::bigint), 0)::numeric as octets, 1024 as limite from storage.objects o
    union all
    select 'Base de données', pg_catalog.pg_database_size(current_database())::numeric, 500
  ) x
$$;
revoke all on function public.place_utilisee() from public, anon, authenticated;

create or replace function public.ecris_organisateur(mot text) returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  insert into public.messages (from_id, to_id, body)
  select a.id, a.id, mot from public.profiles a
  where a.admin and (a.prenom ilike 'rapha%' or not exists (select 1 from public.profiles b where b.admin and b.prenom ilike 'rapha%'));
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.ecris_organisateur(text) from public, anon, authenticated;

create or replace function public.verifie_place() returns integer
language plpgsql security definer set search_path = '' as $$
declare
  r record;
  avant integer;
  p integer;
  n integer := 0;
begin
  for r in select * from public.place_utilisee() loop
    p := case when r.pourcent >= 95 then 95 when r.pourcent >= 80 then 80 else 0 end;
    select a.palier into avant from public.alertes_place a where a.quoi = r.quoi;
    avant := coalesce(avant, 0);
    if p > avant then
      if public.ecris_organisateur('⚠️ Place du serveur : ' || r.quoi || ' à ' || replace(r.pourcent::text, '.', ',') || ' % ('
        || round(r.mo) || ' Mo sur ' || r.limite || '). Il est temps de faire du ménage.') = 0 then continue; end if;
      n := n + 1;
    elsif p < avant and r.pourcent >= avant - 5 then
      continue; -- juste sous le seuil : on attend une vraie baisse avant de réarmer
    end if;
    insert into public.alertes_place (quoi, palier) values (r.quoi, p) on conflict (quoi) do update set palier = excluded.palier;
  end loop;
  return n;
end $$;
revoke all on function public.verifie_place() from public, anon, authenticated;

select cron.schedule('alerte-place', '7 9 * * *', 'select public.verifie_place()');

-- Message d'essai : la notification doit arriver tout de suite
select public.ecris_organisateur('✅ Alerte activée. ' || string_agg(quoi || ' : ' || replace(pourcent::text, '.', ',') || ' %', ', ') || '. Je te préviens à 80 %.') from public.place_utilisee();

select quoi, mo, limite as limite_mo, pourcent from public.place_utilisee();
