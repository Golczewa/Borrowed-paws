# Borrowed Paws w Godot 4.7 Compatibility

F5 rozpoczyna grę w kryjówce kota. Prowadź szopa klawiszami WASD lub strzałkami, a spacją skacz. Podejdź do mapy i naciśnij X, aby wybrać napad, jedną pomoc oraz „Ruszaj na napad”. Przy kocie X rozpoczyna rozmowę, a przy półce pozwala obejrzeć kolekcję. Esc zamyka interakcję.

Na początek dostępne są Nocna wystawa i Skład nad potokiem. Dzwon lub trop z księgi spedycji odkrywa Sortownię. Tamtejsza pieczęć odsłania historię zwróconych listów. Gra zapisuje kampanię przy rozliczeniu próby. Po powrocie do bazy podejdź do kota, żeby usłyszeć jego komentarz.

| Sterowanie | Działanie |
| --- | --- |
| WASD lub strzałki, Spacja, LPM | Ruch, skok i zdolność gatunku |
| E | Przejęcie pobliskiego oznaczonego ciała. Szop czeka, pozostali wracają do rutyny lub ruszają z przygotowanym rozkazem. |
| PPM, Q | Przygotowanie trasy do wskazanego punktu, odwołanie polecenia |
| Tab, F, R | Wybór prośby, rozmowa osobista, przygotowanie rozmowy przez pomocnika |
| B | Przygotowanie transportu do wskazanej skrzyni. Rozkaz startuje po zmianie ciała. |
| X, C, V | Interakcja z łupem, pojemnikiem lub kotem, odłożenie, przekazanie sąsiedniemu ciału |
| Esc | Pauza, wskazówki, sterowanie, restart albo powrót do bazy |
| F3 | Inspekcja NPC pod kursorem podczas testów |

Kota obsługuje aktywny szop z łupem. Jeśli strażnik zarządzi kontrolę przy głównym wyjściu, odciągnij go lub poczekaj na zakończenie kontroli. Przygotowanie bocznego odbioru zmienia położenie kota. Po konfiskacie łup trafia do skrzyni dowodów. Poprzednie ciało pozostaje odpowiedzialne za dostrzeżone zdarzenie, dopóki świadek lub strażnik nie zaobserwuje nowego sprawcy.

## Jak przejść Nocną wystawę

Warsztat z gablotą łączy się z częścią publiczną rampą dostaw i skrótem technicznym. Za warsztatem leży magazyn, gdzie kot może przygotować skrzynię. Główny odbiór jest w galerii, a przygotowany boczny odbiór na placu ekspedycji. Na drodze do galerii znajduje się parawan, za którym można zmienić ciało lub przekazać dzwon.

1. Na początku popatrz na tragarza. Pod jego ciężarem pedał w sali opada, a osłona dzwonu w warsztacie się podnosi. Kiedy odejdzie, osłona opadnie.
2. Podejdź do tragarza i przejmij go klawiszem E. Wskaż pedał prawym przyciskiem myszy. Pozostając w ciele tragarza, podejdź do strażnika przy rampie. Gdy zobaczysz nad nim E, przejmij go. Dopiero teraz tragarz ruszy na pedał.
3. Jako strażnik przejdź do warsztatu. Obejdź gablotę na stronę przeciwną do zatrzasku. Po otwarciu osłony naciśnij X, aby wyjąć dzwon. Strażnik ma dostęp do warsztatu i może jawnie nieść łup. Świadek, który zauważy samą kradzież lub zmianę ciała, może uruchomić alarm przy sznurze.
4. Wróć do szopa. Naciśnij V, by przekazać mu dzwon, następnie E, by wrócić do jego ciała. Podejdź do kota przy wybranym odbiorze i naciśnij X.

Możesz też szarżować dzikiem. Podejdź do mosiężnego zatrzasku, skieruj ruch w jego stronę i naciśnij LPM. Osłona pozostanie otwarta. Odezwie się alarm i spadnie krata krótkiego przejścia. Z dzwonem wrócisz rampą. Boczne wyjście wymaga wybrania tej pomocy przed napadem. G i T na wystawie wymagają uruchomienia gry z argumentem `--heist-debug`. Kratą gabloty steruje jej mechanizm.

## Testy

```text
godot --headless --path . --import
godot --headless --path . --quit-after 120
godot --path . --rendering-method gl_compatibility -- --forest
godot --headless --path . --script res://verification/validate_catalog.gd
godot --headless --path . --fixed-fps 60 --script res://verification/heist_actors.gd
godot --headless --path . --fixed-fps 60 --script res://verification/heist_orders.gd
godot --headless --path . --fixed-fps 60 --script res://verification/heist_order_interruptions.gd
godot --headless --path . --fixed-fps 60 --script res://verification/heist_social.gd -- --heist
godot --headless --path . --fixed-fps 60 --script res://verification/loot_heist.gd -- --heist
godot --headless --path . --fixed-fps 60 --script res://verification/campaign_flow.gd
godot --headless --path . --fixed-fps 60 --script res://verification/playthrough.gd
godot --headless --path . --fixed-fps 60 --script res://verification/playthrough.gd -- --depot-first
godot --path . --rendering-method gl_compatibility --fixed-fps 60 --script res://verification/playthrough.gd -- --exhibition-only
godot --path . --rendering-method gl_compatibility --fixed-fps 60 --script res://verification/playthrough.gd -- --exhibition-only --smash
```

Każdy przebieg `playthrough.gd` używa osobnego profilu w `.godot/`. Na wystawie najpierw prowadzi strażnika do zamkniętej gabloty i sprawdza faktyczną odmowę po X. Po restarcie przechodzi napad z pomocnikiem lub szarżą. Dłuższe przebiegi weryfikują obie kolejności odblokowania Sortowni. Do szybkiego wejścia na wystawę przez scenę aplikacji służy `-- --heist`.

## Dodanie napadu na przykładzie Sortowni

1. Utwórz PawHeist na wzór `content/heists/sorting_office.tres` i zarejestruj w `content/catalog.tres`. Nadaj stabilne identyfikatory, wybierz prefab łupu i pomoce. `unlock_all` wymaga wszystkich faktów, `unlock_any` co najmniej jednego z podanych. `discoveries` wymienia przyznawane odkrycia.
2. W scenie planszy ustaw punkty startowe z ID, przystanki rutyn, postument, pojemniki, punkt meldunku, miejsce zwolnienia i kotwice odbioru. Sortownia zawiera osobną trasę wokół regału. Siatka archiwum ma warstwę dostępu kierowniczki. Zamknięta brama przełącza kolizję i połączenie nawigacyjne. Obejrzyj model każdej wycinanki pod kamerą gry po obróceniu planszy.
3. Obsada Sortowni łączy kuriera-borsuka z kierowniczką-kuną. Współdzielone są fizyka, sterowanie, transport i wspinanie kuny. Dziedziczone prefabrykaty zachowują `Visuals/AnimatedSprite3D` i `SwapArea`. Nowe sylwetki dostarczają siatki w `assets/models/postal/` z dwustronnym malunkiem i drewnianym rantem.
4. W `content/dialogue/sorting_office_security.tres` ustaw relację kuriera z kierowniczką, świadków i role uprawnione do noszenia łupu. Zasoby `sorting_office_inspect.tres` oraz `sorting_office_rounds.tres` określają cel rozmowy, warunki, repliki i skutki. Ostatni wariant każdej prośby jest odpowiedzią domyślną. F3 pokazuje promienie widzenia, pamięć, źródło meldunku i wynik oceny warunków.
5. Sprawdź katalog i oba przejścia kampanii. Do nowego eksponatu wykorzystaj własną scenę 3D. Nowa rodzina skutków rozmowy lub nowa zdolność fizyczna wymaga wykonawcy w GDScripcie. Komentarz lub tekst odnogi dodaje się w kryjówce.

**Nakład na Sortownię w tej sesji.** Powstały plansza z obejściem regału, definicja napadu, trzy zasoby społeczne, dwie nowe figurki z definicjami gatunków, skrytki pocztowe i model pieczęci. Od zapisania pierwszego modelu do poprawionego materiału po teście obrazu minęło około 11 minut pracy równoległej. W tym przedziale powstały też Skład i wspólne mechaniki. Grafikę poprawiano po próbie w rendererze, konfiguracja dialogów i obsady wymagała jednej partii zasobów, a przejście kampanii ujawniło konieczność przesunięcia bocznego odbioru w Składzie. Wspólna sesja dostała konfigurowalne ID strażnika, dane łupu i listy odblokowań. Sortownia korzysta z tych samych systemów świadków, dostawy i zapisu co wystawa. Finałowy tekst o listach jest treścią kryjówki.
