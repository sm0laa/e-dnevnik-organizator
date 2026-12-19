-- Izvrši jednom u projektu koji koristi MojDnevnik. Nema izmjena postojećih tablica.
begin;
create schema mojdnevnik_private;
revoke all on schema mojdnevnik_private from public, anon, authenticated;
grant usage on schema mojdnevnik_private to authenticated;

-- Vlasnik mora imati potvrđenu adresu i važeću sesiju. Funkcija nema parametre
-- i nikad ne čita podatke drugih korisnika u ime pozivatelja.
create function mojdnevnik_private.potvrdeni_korisnik()
returns uuid language sql stable security definer set search_path = '' as $$
  select u.id from auth.users as u
  join auth.sessions as s on s.user_id = u.id
  where u.id = auth.uid()
    and s.id = nullif(auth.jwt()->>'session_id', '')::uuid
    and u.email_confirmed_at is not null
    and u.deleted_at is null
    and (u.banned_until is null or u.banned_until < now())
    and (s.not_after is null or s.not_after > now())
$$;
revoke all on function mojdnevnik_private.potvrdeni_korisnik() from public, anon, authenticated;
grant execute on function mojdnevnik_private.potvrdeni_korisnik() to authenticated;

create table public.mojdnevnik_dnevnici (
  vlasnik uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  verzija uuid not null default gen_random_uuid(),
  sadrzaj text not null check (octet_length(sadrzaj) between 2 and 950000 and json_typeof(sadrzaj::json) = 'object')
);
alter table public.mojdnevnik_dnevnici enable row level security;
revoke all on public.mojdnevnik_dnevnici from public, anon, authenticated;
grant select, delete, insert(sadrzaj), update(sadrzaj) on public.mojdnevnik_dnevnici to authenticated;
create policy "Samo vlastiti dnevnik" on public.mojdnevnik_dnevnici for all to authenticated
  using (vlasnik = (select mojdnevnik_private.potvrdeni_korisnik()))
  with check (vlasnik = (select mojdnevnik_private.potvrdeni_korisnik()));

-- Usporedba verzije sprječava prepisivanje tuđih promjena s drugog uređaja.
create function mojdnevnik_private.nova_verzija()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.verzija := gen_random_uuid();
  return new;
end
$$;
revoke all on function mojdnevnik_private.nova_verzija() from public, anon, authenticated;
create trigger prije_spremanja before update on public.mojdnevnik_dnevnici
  for each row execute function mojdnevnik_private.nova_verzija();
notify pgrst, 'reload schema';
commit;
