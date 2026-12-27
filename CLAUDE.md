# Projekt Starsi

Aplikacja do wspólnej opieki nad starszym rodzicem. Specyfikacja: `PROMPT.md.pdf`.
Interfejs po polsku, kod i nazwy w bazie po angielsku.

## Struktura

- `/supabase`: baza, logowanie, pliki, cała wspólna logika
- `/web`: React + TypeScript (Vite), także strony dla gości
- `/mobile`: Flutter (Android, iOS; web tylko do podglądu podczas pracy)
- `/scripts`: testy, których nie da się zapisać w pgTAP
- `/docs`: m.in. sprawy RODO dla prawnika

## Komendy (katalog główny)

- `npm run db:start` / `npm run db:stop`: lokalne Supabase (Docker Desktop musi działać)
- `npm run db:reset`: odtwarza lokalną bazę z migracji, **kasuje lokalne dane**
- `npm test`: testy bazy, a po nich test gości klikających naraz (nie uruchamiać równolegle)
- `npm run dev`, `npm run build`, `npm run lint` i `npm test` w `/web`
- `npm run test:integration` w `/web`: prawdziwa rejestracja i logowanie na lokalnym Supabase
- `flutter run -d web-server --web-hostname 127.0.0.1 --web-port 5180` w `/mobile`: podgląd
- `flutter analyze` i `flutter test` w `/mobile`
- Lokalne konto testowe: `supabase/seed.sql`, poza repozytorium (nie publikować)
- Podgląd bazy: http://127.0.0.1:54323, testowa poczta: http://127.0.0.1:54324

## Jak pracujemy

- Etapami z PDF. Po każdym: testy, instrukcja sprawdzenia, czekanie na sygnał użytkownika.
- Schemat zmieniamy tylko nową migracją. Zastosowanych migracji nie edytujemy.
- Zrobione etapy: 1, 2 i 3. iOS budujemy w chmurze (brak Maca).

## Decyzje

- **Dostęp:** RLS na każdej tabeli, `anon` nie ma nic. Uprawnienia nadajemy jawnie, na kolumny.
  Nowa tabela wymaga RLS, polityk, grantów i testu w `02_access_test.sql`.
- **Funkcje:** `EXECUTE` jest domyślnie odebrane. Funkcje `security definer` mają pusty
  `search_path` i same sprawdzają dostęp. Pomocnicze są w schemacie `private`.
- **Zapas leku** liczy tylko `private.medication_stock_at`. Klienci czytają `get_medication_stock`
  i nigdy nie liczą sami. „Przyjęty” nie odejmuje dawki drugi raz.
- **Dawka** to `schedule_id` + `local_date`. Zakupy i korekty mają `operation_id`: klient tworzy
  go raz na akcję i używa tego samego przy ponowieniu.
- **Przeliczenie zapasu** (`count`): przez `record_stock_count`. Gdy `get_dose_to_confirm` zwraca
  dawkę (±3 h), ekran pyta, czy została wzięta.
- **Ekrany leków:** `create_medication` zapisuje lek, godziny i pierwszy zapas razem albo wcale,
  `id` tworzy klient. `update_medication` dostaje godziny tylko, gdy się zmieniły.
  `get_todays_doses` liczy „dziś” w strefie osoby.
- **Harmonogram** jest wersjonowany (`valid_from`, `valid_to`), zmiany przez `set_medication_schedule`.
  Zmiana godziny w ciągu dnia może dać dwie dawki tego dnia: interfejs proponuje „od jutra”.
- **Strefa czasowa:** czas w UTC, harmonogram w strefie osoby. Zmiana strefy lub dat leku
  przelicza też dawki od ostatniego przeliczenia zapasu, więc potem trzeba przeliczyć zapas.
- **Kto jedzie** na wizytę: tylko w zadaniu `kind = 'drive'`.
- **Goście:** funkcje `guest_*` wywołuje wyłącznie Edge Function z kluczem serwera. Token widać raz,
  w bazie jest SHA-256. Otwarcie linku nic nie zmienia, zgłoszenie to osobny POST.
- **Pliki:** prywatny bucket `family-files`, ścieżka `{care_recipient_id}/{uuid}.{ext}`,
  krótkie podpisane linki.
- **Konto:** e-mail i hasło. Potwierdzenie konta i reset hasła kodem z e-maila, nie linkiem
  (`supabase/templates`), więc działa tak samo na webie i telefonie. Google na webie jest za flagą
  `VITE_GOOGLE_ENABLED`. Na telefonie otwiera przeglądarkę i wraca linkiem
  `pl.projektstarsi.familycare://login-callback`. Logowanie Apple jeszcze niezrobione, a będzie
  potrzebne przed wydaniem na iOS.
- **Przypomnienia o lekach** ustawia sam telefon (`flutter_local_notifications`) z danych
  `get_reminder_doses`: 30 dni, najwyżej 60 na iPhonie i 150 na Androidzie, na końcu prośba
  o otwarcie aplikacji. Włącza się je osobno na każdym telefonie, nazwy leków są domyślnie ukryte.
  Naciśnięcie przycisku zapisuje się najpierw na telefonie (`pending_mark|...`), potem idzie na
  serwer. Zmiana dokonana na innym urządzeniu dociera do przypomnień po otwarciu aplikacji.
- **Emulator Androida:** po każdym starcie `adb reverse tcp:54321 tcp:54321`, inaczej aplikacja
  nie widzi lokalnego Supabase.
- **Mobile:** elementy Material z pakietu `material_ui`, nie `flutter/material.dart`. Ekrany
  korzystają z interfejsu `Backend`, w testach podmienianego.
- **Kwoty** w groszach (`amount_minor`).
- Klucz serwera nigdy nie trafia do `/web`, `/mobile` ani do repozytorium.
