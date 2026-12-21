# Supabase za MojDnevnik 1.8

Za mrežne funkcije koristi se Supabase Auth i baza projekta. Aplikaciju kao gost možeš koristiti i bez postavljanja baze.

## Nadogradnja s 1.7

Jednom primijeni [SQL za 1.8](20261220211359_mojdnevnik_v18_study_groups.sql) u projektu u kojem već postoji tablica dnevnika iz verzije 1.4. Izvrši migraciju u jednoj transakciji. Ne ponavljaj raniju migraciju. Tek nakon uspješne provjere objavi klijente 1.8. Prijava zadržava postojeći projekt i povratne adrese.

- Stupci dnevnika i provjera vlasnika ostaju isti. Okidač nakon spremanja šalje oznaku izmjene vlasniku u tablicu `public.mojdnevnik_signal`. Publikacija `supabase_realtime` mora uključiti samo tu dodatnu tablicu za ovaj mehanizam. Dnevnike i privatne tablice ne uključuj u publikaciju. Realtime prenosi signal, a klijent provjerava verziju prije čitanja sadržaja. Ako veza nije uspostavljena, klijent povremeno provjerava ima li promjena.
- Tablice za ekipu, sobe, prijateljstva, pošiljke i povijest ostaju u zatvorenoj shemi `mojdnevnik_private`. Pristup ide putem funkcije `public.mojdnevnik_18` za prijavljene korisnike. Interna funkcija provjerava potvrđenu adresu, aktivnu sesiju, prijateljstvo ili članstvo prema vrsti radnje. Za uređaje se čita samo popis prijava trenutačnog korisnika, bez IP adresa ili tokena.
- Pri izmjeni dnevnika čuva se do pet prethodnih stanja s razmakom od najmanje 30 minuta. Postoji još pet mjesta za ručne kopije. Brisanje dnevnika briše i mrežne kopije. Društveni profil korisnik uklanja zasebno. Primljene pošiljke vidljive su 30 dana, a starije se čiste pri sljedećem slanju koje pokrene sudionik.
- Za probu koristi dva potvrđena testna računa i treći bez pozivnice. Potvrdi da treći ne vidi ni sobu ni kopije, da se tuđi zahtjev ne može prihvatiti i da se obveze i raspored ne prenose bez izričitog odabira. Otvori vlastiti račun na dva uređaja, promijeni testni podatak i provjeri da otvoreni unos ostaje netaknut. Pregledaj povijest, spremi kopiju i vrati je.

U 1.8 klijent automatski dopunjava stare zapise zadanim postavkama. Redoslijed kartica, postavke podsjetnika, komprimirane slike i izgled profila dio su dokumenta korisnika. Za mrežni račun slike se prenose nakon spremanja. XP, medalje i niz izračunavaju se iz dnevnika. Dopuštenje uređaja i evidencija prikazanih obavijesti ostaju lokalno. Za podsjetnike se ne registriraju pretplate na poslužitelju.

## Prijava

1. U **Authentication → Sign In / Providers** uključi **Email** i **Confirm email**. Ostavi u predlošku poruke standardnu Supabase poveznicu za potvrdu. Za slanje poruka korisnicima izvan projektnog tima provjeri [SMTP i ograničenja isporuke](https://supabase.com/docs/guides/auth/auth-smtp).
2. Uključi **Google**. U Googleovu OAuth klijentu postavi adresu povratnog poziva koju prikazuje Supabase. Završava s `/auth/v1/callback`. Googleovu tajnu postavi samo u Supabase.
3. U **Authentication → URL Configuration** postavi **Site URL** na adresu web aplikacije sa završnom kosom crtom. Dodaj tu adresu i povratnu adresu za Windows među dopuštene **Redirect URLs**. Za službeno izdanje to su `https://sm0laa.github.io/e-dnevnik-organizator/` i `http://127.0.0.1:53682/finish`. Lokalna adresa služi samo jednokratnom povratku u program.
4. U novom projektu jednom primijeni [SQL za dnevnike](20261218231158_mojdnevnik_v14_private_diaries.sql). Shema `mojdnevnik_private` mora ostati izvan popisa izloženih shema. Nakon toga primijeni SQL za 1.8 prema uputama iznad.
5. U `index.html` zamijeni sadržaj metaoznaka `md-project` i `md-public` vlastitom oznakom projekta i javnim ključem koji počinje sa `sb_publishable_`. Ažuriraj i konstantu `published` te adresu GitHub Pagesa u funkciji `authReturn`. Za Windows ponovno izgradi program s istim postavkama. Ne stavljaj administrativne ključeve u program ili GitHub.

## Dodatna mogućnost za Google kalendar

1. U istom Google Cloud projektu koji koristiš za prijavu u Supabase uključi [Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com). U **Google Auth Platform → Data Access** dodaj opseg `https://www.googleapis.com/auth/calendar.app.created`. Provjeri publiku i dopuštene testne korisnike kad je klijent u načinu testiranja. Zadrži postojeću povratnu adresu za Supabase.
2. Redovna prijava traži samo pristup računu. Gumb **Poveži Google račun** u Vremeniku pokreće zaseban OAuth postupak uz PKCE. Aplikacija uspoređuje korisnika s već otvorenim računom i koristi Googleov `provider_token` samo u memoriji. Nakon zatvaranja ili isteka potrebno je ponoviti povezivanje kalendara. Za tu radnju ne treba novi ključ u HTML-u.
3. U probnom dnevniku dodaj zadaću i odaberi **Sinkroniziraj sada**. Ponovi prijenos i provjeri da postoji samo jedan događaj u kalendaru MojDnevnik. Promijeni rok i ponovi prijenos. Zatim dovrši zadaću i ponovi prijenos. Provjeri da ručno dodani događaji ostaju. Ako API ili korisnički pristanak nisu dostupni, korisnik i dalje može izvesti `.ics`.
4. Promjene idu iz dnevnika u Google samo na korisnikov zahtjev. Za potpuni opoziv ranije dodijeljenog pristupa korisnik može otvoriti [veze s aplikacijama na Google računu](https://myaccount.google.com/connections). Također može izbrisati stvoreni kalendar u Googleu.

[Googleova dokumentacija o uključivanju API-ja](https://developers.google.com/workspace/calendar/api/quickstart/js) · [Dopuštenja za kalendar](https://developers.google.com/workspace/calendar/api/auth) · [Supabase Google Auth](https://supabase.com/docs/guides/auth/social-login/auth-google)

## Podaci i provjere

- Gost i stari lokalni računi čuvaju podatke na uređaju. PDF se čita na uređaju. Prvi prijenos postojećih podataka korisnik potvrđuje. Za prijavljenog korisnika spremaju se uneseni podaci, uključujući ocjene, bilješke, kartice, profil i postavke.
- RLS provjerava vlasnika, potvrđenu adresu i aktivnu sesiju u bazi. Korisnik može mijenjati samo sadržaj svojeg dnevnika. Identitet vlasnika postavlja baza. Svaka izmjena stvara novu oznaku verzije. Klijent provjerava oznaku pri spremanju i brisanju.
- Dnevnik ima ograničenje od 950 000 bajtova. Pri neuspjelom spremanju koristi izvoz JSON kopije prije odjave. Brisanje mrežnog dnevnika uklanja njegov sadržaj i zadržava mogućnost ponovne prijave.
- Google koristi PKCE. Za web se privremeni verifikator čuva u kartici koja je započela prijavu. Zadani preglednik na Windowsu prosljeđuje samo jednokratni kod. Pristupni token ostaje u memoriji aplikacije. Kad je pamćenje prijave uključeno, zamjenski token za obnovu sprema se šifriran u IndexedDB. I ključ i šifrirani zapis pripadaju istom profilu i istom web-izvoru. Aplikacija provjerava identitet nakon obnove i dopušta otvaranje samo pripadajućeg dnevnika. Za rotaciju tokena među karticama koristi Web Locks kad je dostupan. Odjava zaboravlja prijavu i traži opoziv trenutačne sesije. Na istoj domeni hostaj samo sadržaj kojem vjeruješ. Potvrda e-pošte i obnova lozinke otvaraju web aplikaciju.
- Nakon promjene konfiguracije provjeri potvrdu e-pošte i obnovu lozinke s probnom adresom, prijavu Googleom i povratak u aplikaciju, odjavu, prijenos između dva uređaja te izolaciju dvaju različitih korisnika. Koristi izmišljene ocjene.
