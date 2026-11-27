# Uruchomienie i test etapów 1–3

F5 uruchamia scenę aplikacji i dotychczasowy las. Planszę roboczą wystawy można otworzyć w edytorze jako `scenes/heists/heist_session.tscn` i uruchomić F6. Aby przejść przez produkcyjne wejście aplikacji, w katalogu projektu uruchom:

```text
godot --path . --rendering-method gl_compatibility -- --heist
```

Na planszy wystawy poruszaj się WASD lub strzałkami. E przejmuje pobliskie oznaczone ciało, Spacja skacze, LPM uruchamia zdolność gatunku. Podczas sterowania mieszkańcem wskaż cel prawym przyciskiem myszy. Sprawdź trasę i przejmij kolejne ciało, aby pomocnik ruszył. Q odwołuje polecenie. G otwiera lub zamyka bramę, a T symuluje kontrolę i zwolnienie ciała. Na zaplecze mają dostęp pracownica i strażnik. Po przerwaniu polecenia trzeba przygotować nowe.

Test integracyjny korzysta z rzeczywistych scen i fizyki. Wymaga zakończonego importu.

```text
godot --headless --path . --import
godot --headless --path . --quit-after 120
godot --headless --path . --fixed-fps 60 --script res://verification/heist_actors.gd
godot --headless --path . --fixed-fps 60 --script res://verification/heist_orders.gd -- --heist
godot --headless --path . --fixed-fps 60 --script res://verification/heist_order_interruptions.gd -- --heist
```

W edytorze zacznij od `content/heists/night_exhibition.tres`. Każdy członek obsady ma identyfikator ciała, gatunek, rolę, identyfikator punktu startu oraz listę punktów rutyny. Markery z pasującymi ID znajdują się w `scenes/heists/night_exhibition/board.tscn`. Dwa dziki korzystają z tej samej definicji gatunku. Dozwolone role i warstwa nawigacyjna zaplecza są ustawione na węźle Staff. Brama steruje zarówno fizyczną przeszkodą, jak i połączeniem siatek nawigacyjnych.
