# Aufstieg – Vom Kredit zum Konzern

Realistische Wirtschaftssimulation in Godot 4. Spieldesign siehe [DESIGN.md](DESIGN.md).

## Stand
- **M1 Kernsimulation** ✅ Makroökonomie, 5 Branchen, 25 KI-Firmen mit Buchhaltung, Börse mit agentenbasierter Kursbildung
- **M2 Ebene 1 spielbar** ✅ Spielfigur mit Job, Startkredit, Girokonto/Dispo, Tagesgeld, Ratenkrediten, Bonität, Depot mit Orders, Abgeltungssteuer, Lebensereignissen, Oberfläche, Speichern/Laden
- **M3 Tiefe Börse** ✅ ETFs, Anleihen, Rohstoffe/Gold, Krypto, Optionsscheine, Wertpapierkredit, Leerverkauf, Splits, Rückkäufe, Kapitalerhöhungen, Analysten
- **M4 Kleingewerbe** ✅ Kiosk, Onlineshop, Foodtruck, Reparaturservice, Café: Businessplan, Gründerkredit, Personal, Preis und Marketing, Geschäftskonto mit Haftung, EÜR, Umsatzsteuer mit Kleinunternehmerregelung, Gewerbesteuer, Einkommensteuer mit Vorauszahlungen
- **M3b Immobilien** ✅ 4 Städte, Wohnungen/Mehrfamilienhäuser/Gewerbe, Kaufnebenkosten, Baufinanzierung mit Zinsbindung, Vermietung mit Mietspiegel, Sanierung, Eigenheim, AfA und Einkommensteuerbescheid, Verkauf mit 10-Jahres-Frist

## Spielen
```powershell
& "D:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --path .
```
Oder das Projekt im Godot-Editor öffnen und F5 drücken.

**Im Browser / auf dem iPad:** https://6dw865b5dj-source.github.io/aufstieg/ (Spielstände liegen im jeweiligen Browser). Neue Webversion veröffentlichen: `bash tools/deploy_web.sh` (baut den Web-Export und lädt ihn auf den Zweig `gh-pages`). Spielstände liegen unter `%APPDATA%\Godot\app_userdata\Aufstieg\saves`.

Steuerung: Leertaste = Pause/Weiter, Tasten 1–6 = Tempo (Pause, ¼, ½, 1, 5, 20 Tage pro Sekunde; bei ½× dauert ein Spieljahr etwa 12 Minuten). Bei wichtigen Ereignissen (Order ausgeführt, Rate geplatzt, Jobverlust) hält das Spiel automatisch an.

## Aufbau
| Ordner | Inhalt |
|---|---|
| `sim/` | Reine Simulationslogik (keine Nodes), Einstieg `game_world.gd` |
| `data/` | Land, Steuern, Rohstoffe, Branchen, Strategien, Startfirmen, Spielerstart, Broker, Lebensereignisse, Wertpapiere, Immobilienmarkt, Geschäftsideen (JSON) |
| `ui/` | Oberfläche: `game_ui.gd` (Rahmen, Zeitsteuerung), `screens/` (Bildschirme), `line_chart.gd` |
| `tests/` | Headless-Läufe und Prüfungen |

| Datei | Aufgabe |
|---|---|
| `game_world.gd` | Zeitablauf, Monats-/Quartals-/Jahresabschlüsse, Termine, Insolvenzen, Neugründungen |
| `macro.gd` | Konjunkturregime, Inflation, Leitzins (Taylor-Regel), Arbeitslosigkeit, Löhne, Rohstoffe |
| `industry.gd` | Marktnachfrage und Verteilung auf Anbieter (Qualität, Marke, Preis, Reichweite) |
| `company.gd` | Produktion, Absatz, GuV, Bilanz, Steuern mit Verlustvortrag, Kredite, Dividenden |
| `company_ai.gd` | Quartalsentscheidungen der KI-Firmen |
| `stock.gd`, `stock_exchange.gd` | Fairer Wert, Kursbildung, Index NLX, Spread und Markteinfluss |
| `player.gd` | Spielfigur: Job, Konten, Kredite, Bonität, Depot, Orders, Steuern, Lebensereignisse |
| `save_game.gd` | Speichern per Wiederholung (Seed + Spieleraktionen) |
| `instrument.gd`, `markets.gd`, `instruments/` | Gemeinsame Wertpapier-Basis; ETFs, Anleihen, Rohstoff-ETCs, Krypto, Optionsscheine |
| `real_estate_market.gd`, `property.gd` | Immobilienmarkt je Stadt, Objekte, Bauzinsen, Angebote |
| `enterprise.gd`, `business.gd` | Einzelunternehmen (Konto, Kredit, Steuern) und Betriebe (Nachfrage, Personal, Ereignisse) |
| `re_portfolio.gd` | Immobilien des Spielers: Kauf, Finanzierung, Vermietung, Sanierung, Verkauf, Vermietungseinkünfte |

## Testen
Einmalig importieren (registriert die Klassennamen):
```powershell
& "D:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . --import
```
Eine Welt über 20 Jahre:
```powershell
& "D:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . -s res://tests/run_sim.gd -- --years=20 --seed=42
```
Balancing über 10 Welten:
```powershell
& "D:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . -s res://tests/run_sim.gd -- --years=40 --seed=1 --seeds=10
```
Spielerlogik (Lohnsteuer, Abgeltungssteuer, Kredite, Orders, Insolvenz, Speichern/Laden):
```powershell
& "D:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . -s res://tests/test_player.gd
```
Anlageklassen, Wertpapierkredit, Leerverkauf, Kapitalmaßnahmen:
```powershell
& "D:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . -s res://tests/test_markets.gd
```
Immobilien (Markt über 40 Jahre, Kauf, Finanzierung, Miete, Steuer, Verkauf, Zwangsversteigerung):
```powershell
& "D:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . -s res://tests/test_realestate.gd
```
Rendite einer Musterinvestition je Stadt: `-s res://tests/re_balance.gd`

Kleingewerbe (Gründung, Kredit, Personal, Steuern, Haftung, Speichern/Laden):
```powershell
& "D:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . -s res://tests/test_business.gd
```
Gewinn je Geschäftsidee und Stadt: `-s res://tests/biz_balance.gd` (mit `-- --employed` nebenberuflich)

Screenshots aller Bildschirme (mit Fenster): `--path . -- --shot=<Ordner>`

`run_sim.gd` prüft außerdem Determinismus (gleicher Seed = gleiche Welt), Kalender/Feiertage und die Bilanzgleichung jeder Firma auf den Cent.
