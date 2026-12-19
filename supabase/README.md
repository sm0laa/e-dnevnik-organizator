# Supabase za MojDnevnik 1.5

Objavljena aplikacija koristi Supabase Auth i jednu tablicu za mrežne dnevnike. Ako koristiš službeno izdanje, samo otvori **Prijava** u aplikaciji. Ove su upute za postavljanje vlastite instance.

Za nadogradnju s 1.4 ne mijenjaš tablice, pravila pristupa ili povratne adrese. Raspored, popis za torbu, rezultati kviza i pragovi ocjena dio su istog dokumenta.

## Prijava

1. U **Authentication → Sign In / Providers** uključi **Email** i **Confirm email**. Ostavi u predlošku poruke standardnu Supabase poveznicu za potvrdu. Za slanje poruka korisnicima izvan projektnog tima provjeri [SMTP i ograničenja isporuke](https://supabase.com/docs/guides/auth/auth-smtp).
2. Uključi **Google**. U Googleovu OAuth klijentu postavi adresu povratnog poziva koju prikazuje Supabase. Završava s `/auth/v1/callback`. Googleovu tajnu postavi samo u Supabase.
3. U **Authentication → URL Configuration** postavi **Site URL** na adresu web aplikacije sa završnom kosom crtom. Dodaj tu adresu i povratnu adresu za Windows među dopuštene **Redirect URLs**. Za službeno izdanje to su `https://sm0laa.github.io/e-dnevnik-organizator/` i `http://127.0.0.1:53682/finish`. Lokalna adresa služi samo jednokratnom povratku u program.
4. U novom projektu jednom primijeni [SQL za dnevnike](20261218231158_mojdnevnik_v14_private_diaries.sql). Shema `mojdnevnik_private` mora ostati izvan popisa izloženih shema. Web klijent koristi samo tablicu `public.mojdnevnik_dnevnici` preko Data API-ja.
5. U `index.html` zamijeni sadržaj metaoznaka `md-project` i `md-public` vlastitom oznakom projekta i javnim ključem koji počinje sa `sb_publishable_`. Ažuriraj i konstantu `published` te adresu GitHub Pagesa u funkciji `authReturn`. Za Windows ponovno izgradi program s istim postavkama. Ne stavljaj administrativne ključeve u program ili GitHub.

## Podaci i provjere

- Gost i stari lokalni računi čuvaju podatke na uređaju. PDF se čita na uređaju. Prvi prijenos postojećih podataka korisnik potvrđuje. Za prijavljenog korisnika spremaju se uneseni podaci, uključujući ocjene, bilješke, kartice, profil i postavke.
- RLS provjerava vlasnika, potvrđenu adresu i aktivnu sesiju u bazi. Korisnik može mijenjati samo sadržaj svojeg dnevnika. Identitet vlasnika postavlja baza. Svaka izmjena stvara novu oznaku verzije. Klijent provjerava oznaku pri spremanju i brisanju.
- Dnevnik ima ograničenje od 950 000 bajtova. Pri neuspjelom spremanju koristi izvoz JSON kopije prije odjave. Brisanje mrežnog dnevnika uklanja njegov sadržaj i zadržava mogućnost ponovne prijave.
- Google koristi PKCE. Za web se privremeni verifikator čuva u kartici koja je započela prijavu. Zadani preglednik na Windowsu prosljeđuje samo jednokratni kod. Pristupni token ostaje u memoriji aplikacije. Kad je pamćenje prijave uključeno, zamjenski token za obnovu sprema se šifriran u IndexedDB. I ključ i šifrirani zapis pripadaju istom profilu i istom web-izvoru. Aplikacija provjerava identitet nakon obnove i dopušta otvaranje samo pripadajućeg dnevnika. Za rotaciju tokena među karticama koristi Web Locks kad je dostupan. Odjava zaboravlja prijavu i traži opoziv trenutačne sesije. Na istoj domeni hostaj samo sadržaj kojem vjeruješ. Potvrda e-pošte i obnova lozinke otvaraju web aplikaciju.
- Nakon promjene konfiguracije provjeri potvrdu e-pošte i obnovu lozinke s probnom adresom, prijavu Googleom i povratak u aplikaciju, odjavu, prijenos između dva uređaja te izolaciju dvaju različitih korisnika. Koristi izmišljene ocjene.
