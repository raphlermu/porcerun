-- Porce'run : les admins peuvent enlever une annonce des Actus (peut être relancé sans risque)
drop policy if exists "announcements_delete_admin" on public.announcements;
create policy "announcements_delete_admin" on public.announcements for delete to authenticated
  using (exists (select 1 from public.profiles a where a.id = auth.uid() and a.admin));
grant delete on public.announcements to authenticated;

-- Enlève les annonces affichées aujourd'hui
delete from public.announcements;

select 'C''est bon, annonce enlevée' as resultat;
