# Aufstieg – Hinweise für Claude

Realistische Wirtschaftssimulation in Godot 4.7 (GDScript): Start als Privatperson mit 1.000 € Kredit, Aufstieg über Börse, Immobilien und Kleingewerbe bis zum Monopol. Gesamtes Design und Stand: [DESIGN.md](DESIGN.md) (Abschnitt 14 = Roadmap und Stand je Meilenstein), Aufbau und Befehle: [README.md](README.md). Spielsprache und Doku: Deutsch.

## Arbeitsweise
- Der Nutzer entscheidet: Neue Meilensteine erst nach Rückfrage starten; **committen nur, wenn der Nutzer es sagt**. Nach einem Meilenstein fragen, ob er erst anspielen möchte.
- Das Repository ist **öffentlich**: keine Klarnamen, privaten E-Mail-Adressen oder Windows-Benutzerpfade in Dateien oder Commits. Git-Identität: `6dw865b5dj-source <6dw865b5dj-source@users.noreply.github.com>`.
- Commit-Nachrichten auf Deutsch, eine Zeile Titel plus Stichpunkte; Meilensteine bekommen ein Tag (`m2`, `m3`, `m3b`, `m4`, …).
- Simulation (`sim/`) strikt getrennt von der Oberfläche (`ui/`), alles headless testbar. Geld immer als int in Cent (`Money`). Deterministisch: jeder Zufall über einen `SimRng` mit Seed; Spielerzustand ändert sich nur über `GameWorld.act()` (Speichern = Seed + Aktionsliste). Neue Spielmechanik → `SAVE_VERSION` in `sim/save_game.gd` erhöhen.
- Neue Funktionen bekommen Tests in `tests/` und Balancing gegen die Zielwerte in DESIGN.md §13 (Börse: Index ≈ 8 % p. a., Vola ≈ 16–17 %, Insolvenzen ≈ 1 % p. a.). Börsen-Balancing darf sich durch andere Systeme nicht ändern (eigene Zufallsgeneratoren je System).

## Befehle (Linux / Cloud-Sitzung)
```bash
bash tools/get_godot.sh              # lädt Godot 4.7.2 nach .godot-bin/ (einmal je Sitzung)
bash tools/run_tests.sh              # importiert und führt alle Testsuiten aus (~1 Min.)
G=$(bash tools/get_godot.sh | tail -1)
$G --headless --path . -s res://tests/run_sim.gd -- --years=40 --seed=1 --seeds=10 --quiet   # Börsen-Balancing
$G --headless --path . -s res://tests/biz_balance.gd                                          # Gewerbe-Balancing
$G --headless --path . -s res://tests/re_balance.gd                                           # Immobilien-Rendite
```
Klassennamen (`class_name`) werden erst nach `--import` gefunden; `run_tests.sh` erledigt das.

## Webversion
- Live: https://6dw865b5dj-source.github.io/aufstieg/ (Spielstände im Browser, getrennt vom PC).
- GitHub Actions (`.github/workflows/web.yml`) testet jeden Push; auf `main` wird danach automatisch exportiert und nach `gh-pages` veröffentlicht. Arbeit aus Cloud-Sitzungen kommt per Zweig/Pull Request; nach dem Merge auf `main` ist die Webversion in ein bis zwei Minuten aktuell.
- Lokal unter Windows: `bash tools/deploy_web.sh`.
- Export-Voreinstellung „Web“ in `export_presets.cfg`: ohne Threads, ohne PWA/Service Worker (sonst sieht das iPad alte Versionen).
