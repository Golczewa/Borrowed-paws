# Borrowed Paws w Godot 4.7 Compatibility

F5 otwiera kryjówkę kota. Wybierz napad, jedną pomoc i „Ruszaj na napad”. Na początek dostępne są Nocna wystawa i Skład nad potokiem. Dzwon lub trop z księgi spedycji odkrywa Sortownię. Tamtejsza pieczęć odsłania historię zwróconych listów w kryjówce. Gra zapisuje kampanię przy rozliczeniu próby. Wznawiasz ją w bazie.

| Sterowanie | Działanie |
| --- | --- |
| WASD lub strzałki, Spacja, LPM | Ruch, skok i zdolność gatunku |
| E | Przejęcie pobliskiego oznaczonego ciała. Szop czeka, pozostali wracają do rutyny lub ruszają z przygotowanym rozkazem. |
| PPM, Q | Przygotowanie trasy do wskazanego punktu, odwołanie polecenia |
| Tab, F, R | Wybór prośby, rozmowa osobista, przygotowanie rozmowy przez pomocnika |
| B | Przygotowanie transportu do wskazanej skrzyni. Rozkaz startuje po zmianie ciała. |
| X, C, V | Interakcja z łupem, pojemnikiem lub kotem, odłożenie, przekazanie sąsiedniemu ciału |
| Esc | Pauza, wskazówki, sterowanie, restart albo powrót do bazy |
| G, F3 | Zmiana stanu bramy i inspekcja NPC pod kursorem podczas testów |

Kota obsługuje aktywny szop z łupem. Jeśli strażnik zarządzi kontrolę przy głównym wyjściu, odciągnij go lub poczekaj na zakończenie kontroli. Przygotowanie bocznego odbioru zmienia położenie kota. Po konfiskacie łup trafia do skrzyni dowodów. Poprzednie ciało pozostaje odpowiedzialne za dostrzeżone zdarzenie, dopóki świadek lub strażnik nie zaobserwuje nowego sprawcy.

## Testy

```text
godot --headless --path . --import
godot --headless --path . --quit-after 120
godot --path . --rendering-method gl_compatibility -- --forest
godot --headless --path . --script res://verification/validate_catalog.gd
godot --headless --path . --fixed-fps 60 --script res://verification/heist_actors.gd
godot --headless --path . --fixed-fps 60 --script res://verification/heist_orders.gd -- --heist
godot --headless --path . --fixed-fps 60 --script res://verification/heist_order_interruptions.gd -- --heist
godot --headless --path . --fixed-fps 60 --script res://verification/heist_social.gd -- --heist
godot --headless --path . --fixed-fps 60 --script res://verification/loot_heist.gd -- --heist
godot --headless --path . --fixed-fps 60 --script res://verification/campaign_flow.gd
godot --headless --path . --fixed-fps 60 --script res://verification/playthrough.gd
godot --headless --path . --fixed-fps 60 --script res://verification/playthrough.gd -- --depot-first
```

Ostatnie dwa przebiegi zaczynają z oddzielnymi profilami w `.godot/`. Prowadzą szopa i przejętego strażnika przez rzeczywistą planszę przy pomocy wejść gracza. Sprawdzają podniesienie, przekazanie, dostawę i powrót do kryjówki w obu kolejnościach. Do szybkiego wejścia na wystawę przez scenę aplikacji służy `-- --heist`.

## Dodanie napadu na przykładzie Sortowni

1. Utwórz PawHeist na wzór `content/heists/sorting_office.tres` i zarejestruj w `content/catalog.tres`. Nadaj stabilne identyfikatory, wybierz prefab łupu i pomoce. `unlock_all` wymaga wszystkich faktów, `unlock_any` co najmniej jednego z podanych. `discoveries` wymienia przyznawane odkrycia.
2. W scenie planszy ustaw punkty startowe z ID, przystanki rutyn, postument, pojemniki, punkt meldunku, miejsce zwolnienia i kotwice odbioru. Sortownia zawiera osobną trasę wokół regału. Siatka archiwum ma warstwę dostępu kierowniczki. Zamknięta brama przełącza kolizję i połączenie nawigacyjne. Obejrzyj model każdej wycinanki pod kamerą gry po obróceniu planszy.
3. Obsada Sortowni łączy kuriera-borsuka z kierowniczką-kuną. Współdzielone są fizyka, sterowanie, transport i wspinanie kuny. Dziedziczone prefabrykaty zachowują `Visuals/AnimatedSprite3D` i `SwapArea`. Nowe sylwetki dostarczają siatki w `assets/models/postal/` z dwustronnym malunkiem i drewnianym rantem.
4. W `content/dialogue/sorting_office_security.tres` ustaw relację kuriera z kierowniczką, świadków i role uprawnione do noszenia łupu. Zasoby `sorting_office_inspect.tres` oraz `sorting_office_rounds.tres` określają cel rozmowy, warunki, repliki i skutki. Ostatni wariant każdej prośby jest odpowiedzią domyślną. F3 pokazuje promienie widzenia, pamięć, źródło meldunku i wynik oceny warunków.
5. Sprawdź katalog i oba przejścia kampanii. Do nowego eksponatu wykorzystaj własną scenę 3D. Nowa rodzina skutków rozmowy lub nowa zdolność fizyczna wymaga wykonawcy w GDScripcie. Komentarz lub tekst odnogi dodaje się w kryjówce.

**Nakład na Sortownię w tej sesji.** Powstały plansza z obejściem regału, definicja napadu, trzy zasoby społeczne, dwie nowe figurki z definicjami gatunków, skrytki pocztowe i model pieczęci. Od zapisania pierwszego modelu do poprawionego materiału po teście obrazu minęło około 11 minut pracy równoległej. W tym przedziale powstały też Skład i wspólne mechaniki. Grafikę poprawiano po próbie w rendererze, konfiguracja dialogów i obsady wymagała jednej partii zasobów, a przejście kampanii ujawniło konieczność przesunięcia bocznego odbioru w Składzie. Wspólna sesja dostała konfigurowalne ID strażnika, dane łupu i listy odblokowań. Sortownia korzysta z tych samych systemów świadków, dostawy i zapisu co wystawa. Finałowy tekst o listach jest treścią kryjówki.
