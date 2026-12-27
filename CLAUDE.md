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
- Podgląd bazy: http://127.0.0.1:54323, testowa poczta: http://127.0.0.1:54324

## Jak pracujemy

- Etapami z PDF. Po każdym: testy, instrukcja sprawdzenia, czekanie na sygnał użytkownika.
- Schemat zmieniamy tylko nową migracją. Zastosowanych migracji nie edytujemy.
- Android Studio instalujemy najpóźniej przed etapem 3. iOS budujemy w chmurze (brak Maca).

## Decyzje

- **Dostęp:** RLS na każdej tabeli, `anon` nie ma nic. Uprawnienia nadajemy jawnie, na kolumny.
  Nowa tabela wymaga RLS, polityk, grantów i testu w `02_access_test.sql`.
- **Funkcje:** `EXECUTE` jest domyślnie odebrane. Funkcje `security definer` mają pusty
  `search_path` i same sprawdzają dostęp. Pomocnicze są w schemacie `private`.
- **Zapas leku** liczy tylko `private.medication_stock_at`. Klienci czytają `get_medication_stock`
  i nigdy nie liczą sami. „Przyjęty” nie odejmuje dawki drugi raz.
- **Dawka** to `schedule_id` + `local_date`. Zakupy i korekty mają `operation_id`: klient tworzy
  go raz na akcję i używa tego samego przy ponowieniu.
- **Przeliczenie zapasu** (`count`): gdy pora dawki jest blisko, zapytać, czy została wzięta,
  i ustawić `p_doses_cutoff_at`.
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
  (`supabase/templates`), więc działa tak samo na webie i telefonie. Google jest za flagą
  `VITE_GOOGLE_ENABLED`; na telefonie i logowanie Apple jeszcze niezrobione.
- **Mobile:** elementy Material z pakietu `material_ui`, nie `flutter/material.dart`. Ekrany
  korzystają z interfejsu `Backend`, w testach podmienianego.
- **Kwoty** w groszach (`amount_minor`).
- Klucz serwera nigdy nie trafia do `/web`, `/mobile` ani do repozytorium.
