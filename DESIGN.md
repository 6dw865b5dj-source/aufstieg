# AUFSTIEG – Vom Kredit zum Konzern
*Game Design Document · Arbeitstitel · Version 0.2 · Stand 29.11.2026*

---

## 1. Vision

Eine **realistische Wirtschaftssimulation**, in der der Spieler als Privatperson mit einem **Konsumkredit über 1.000 €** startet und sich über Börse, Kleingewerbe und eigene Unternehmen bis zur **vollständigen Marktbeherrschung** hocharbeitet.

**Kernversprechen:**
- *Jede Zahl hat eine Ursache.* Aktienkurse entstehen aus Firmenzahlen, Konjunktur, Zinsen und dem Verhalten anderer Marktteilnehmer, nie aus reinem Zufall.
- *Ein Weg, viele Strategien.* Man kann als Investor über Beteiligungen aufsteigen, als Unternehmer über eigene Firmen oder beides kombinieren.
- *Fließende Ebenen.* Es gibt keine Levelgrenzen. Was der Spieler darf, ergibt sich aus Kapital, Rechtsform und Bonität.

**Zielgruppe:** Spieler, die Tiefe, Zahlen und langfristige Planung mögen.

---

## 2. Spielziel: Monopol / totale Übernahme

### 2.1 Siegbedingung
Der Spieler gewinnt, wenn er **in jeder Branche der Spielwelt die Kontrolle hat**. Kontrolle in einer Branche bedeutet:
- eigene bzw. beherrschte Firmen (≥ 50 % Stimmrechte) halten zusammen **≥ 70 % Marktanteil** (Umsatz), **und**
- **kein konkurrenzfähiger Wettbewerber** mit ≥ 10 % Marktanteil ist mehr übrig.

Die Schwellen sind als Szenario-Parameter einstellbar. Alternative Siegmodi:
- *Totale Übernahme:* alle börsennotierten Unternehmen ≥ 50 % in Spielerhand
- *Vermögensziel:* z. B. 1 Mrd. € Nettovermögen (Einsteigermodus)

### 2.2 Niederlage
- **Privatinsolvenz:** Zahlungsunfähigkeit als Privatperson, solange keine haftungsbeschränkte Gesellschaft dazwischen steht
- **Unternehmensinsolvenz** der Holding (hartes Game Over) bzw. einzelner Töchter (nur Verlust dieser Firma)
- Optionaler Zeitlimit-Modus (z. B. 40 Spieljahre)

### 2.3 Der zentrale Gegenspieler: das Kartellamt
Das Spielziel „Monopol“ steht bewusst im Konflikt mit dem realistischen Wettbewerbsrecht. Daraus entsteht die Spannung im Endgame (Details in Abschnitt 9.4).
- Die Wettbewerbsbehörde (Spielname: *Bundeswettbewerbsamt*) prüft Fusionen und kann sie **untersagen** oder **nur mit Auflagen genehmigen**, etwa dem Verkauf von Sparten.
- Der Spieler muss das umgehen: organisches Wachstum statt Übernahme, Konkurrenten in die Insolvenz drängen (Preiskampf), Übernahmen kleiner Firmen unter den Schwellen, Timing.
- Missbrauchsaufsicht: Wer marktbeherrschend ist und das missbraucht (Monopolpreise), riskiert Bußgelder.

---

## 3. Zeitmodell

| Einheit | Bedeutung |
|---|---|
| 1 Tick | 1 Kalendertag; Börse nur an Handelstagen (Mo–Fr, Feiertage) |
| Monat | Gehalt, Miete, Kreditraten, Lohnzahlungen |
| Quartal | Quartalsberichte aller Firmen, Umsatzsteuer-Voranmeldung |
| Jahr | Jahresabschluss, Steuerbescheid, Hauptversammlungen, Dividenden |

- **Geschwindigkeiten:** Pause · 1× (1 Tag/s) · 2× · 5× · Max
- **Auto-Pause** bei wichtigen Ereignissen (einstellbar): Orderausführung, Quartalszahlen eigener Positionen, Margin Call, Kartellbescheid
- Startjahr ist frei wählbar, die Spielwelt ist fiktiv (fiktive Firmen und Marken, ein fiktives Land mit deutschem Rechts- und Steuersystem)

---

## 4. Makroökonomie

Die Makroebene treibt Nachfrage, Zinsen und Börsenstimmung.

### 4.1 Größen
| Größe | Modell |
|---|---|
| **Konjunktur** (Outputlücke) | Regime-Wechsel-Modell: Aufschwung, Boom, Abschwung, Rezession. Übergangswahrscheinlichkeiten pro Monat, dazu ein AR(1)-Rauschen |
| **BIP-Wachstum** | Trend (~1,3 % p. a.) plus Konjunkturkomponente |
| **Inflation** π | Folgt mit Verzögerung der Outputlücke, dazu Schocks (z. B. Energiepreis) |
| **Leitzins** i | Taylor-Regel: `i = r* + π + 0,5·(π − π*) + 0,5·Outputlücke`, mit r* = 0,5 %, π* = 2 %, geglättet, Schritte von 0,25 % pro Sitzung (alle 6 Wochen) |
| **Arbeitslosigkeit** | Okun-Gesetz: steigt bei negativer Outputlücke |
| **Löhne** | Wachsen mit Inflation + Produktivität, reagieren auf Arbeitslosigkeit |
| **Rohstoffpreise** | Eigener stochastischer Prozess je Rohstoff (mean-reverting mit Schocks) |

### 4.2 Wirkung
- Höherer Leitzins → höhere Kreditzinsen → weniger Investitionen und Konsum → niedrigere Bewertungen (höherer Diskontsatz)
- Rezession → weniger Konsum, vor allem bei Luxusgütern (hohe Einkommenselastizität), Grundbedarf bleibt stabil

---

## 5. Märkte und Nachfrage

### 5.1 Branchen (Startumfang Prototyp: 5)
| Branche | Charakter |
|---|---|
| Lebensmittel / Einzelhandel | Stabil, niedrige Marge, konjunkturunabhängig |
| Elektronik | Zyklisch, forschungsgetrieben, hohe Volatilität |
| Bekleidung | Markenabhängig, saisonal |
| Automobil | Kapitalintensiv, stark zyklisch |
| Energie | Rohstoffabhängig, Dividendenwerte |

Ausbau später: Banken, Pharma, Bau/Immobilien, Logistik, Medien, Telekommunikation.

### 5.2 Nachfragemodell je Produktmarkt
**Gesamtnachfrage** eines Produktmarkts pro Periode:

```
Q_markt = Basis · (Einkommensindex)^ε_E · (Preisindex_markt)^(−ε_P) · Saison(t)
```

**Marktanteil** von Anbieter j (Logit- bzw. Attraktivitätsmodell):

```
A_j = Qualität_j^a · Marke_j^b · Verfügbarkeit_j^c · (Preis_j / Ø-Preis)^(−d)
Anteil_j = A_j / Σ A
```

- Gewichte a, b, c, d unterscheiden sich je Branche (Lebensmittel: preissensibel; Bekleidung: markensensibel; Elektronik: qualitätssensibel)
- Marke baut sich durch Marketing auf und verfällt ohne Marketing langsam
- Qualität ergibt sich aus Forschung, Rohstoffqualität und Produktionstechnik

---

## 6. Unternehmen

Jede Firma, ob KI oder Spieler, wird **identisch simuliert**. Das ist Voraussetzung für Realismus und für Übernahmen.

### 6.1 Rechnungswesen (vollständig)
- **GuV:** Umsatz − Wareneinsatz − Personal − Marketing − F&E − Miete − Abschreibungen = EBIT − Zinsen = EBT − Steuern = Jahresüberschuss
- **Bilanz:** Anlagevermögen, Vorräte, Forderungen, Kasse | Eigenkapital, Rückstellungen, Kredite, Verbindlichkeiten
- **Cashflow-Rechnung:** operativ, Investition, Finanzierung
- Abschreibungen linear nach Nutzungsdauer
- Kennzahlen: KGV, KBV, EV/EBITDA, Eigenkapitalquote, Verschuldungsgrad, Marge, ROE

### 6.2 Operatives Modell (für Ebene 3, vereinfacht für KI-Firmen bereits ab Ebene 1)
- **Standorte:** Läden, Fabriken, Lager, Büros, Forschungszentren
- **Lieferkette:** Rohstoff → Fabrik → Lager → Laden/Großhandel; Einkauf extern oder bei eigenen Töchtern
- **Personal:** Anzahl, Lohn, Qualifikation, Fluktuation; Kündigungsfristen und Abfindungen
- **Kapazitäten** und Auslastung; Fixkosten-Degression

### 6.3 KI-Firmen
- **Strategietypen:** Kostenführer, Qualitätsführer, Nischenanbieter, aggressiver Expansionist, konservativer Dividendenzahler
- **Entscheidungen pro Quartal:** Preise, Marketingbudget, F&E, Kapazitätsausbau, Dividende, Kapitalerhöhung, Kreditaufnahme, eigene Übernahmen
- **Management-Qualität** als versteckter Wert: beeinflusst die Entscheidungsgüte und ist über Ergebnisse indirekt erkennbar
- KI-Firmen können **pleitegehen**, **neu gegründet** werden und **an die Börse gehen** (IPO). So bleibt die Welt lebendig.

---

## 7. Börse und Finanzmärkte

### 7.1 Handelbare Instrumente
| Instrument | Ab | Anmerkung |
|---|---|---|
| Aktien | Start | Kernmechanik |
| Index-Fonds (ETF) | Start | Auf einen fiktiven Leitindex und Branchenindizes |
| Anleihen (Staat/Firmen) | Start | Kupon, Laufzeit, Kurs reagiert auf Zinsen und Bonität |
| Tagesgeld / Festgeld | Start | Zins folgt dem Leitzins |
| Wertpapierkredit (Margin) | Bonität + Depot ≥ 5.000 € | Beleihungswerte je Papier, Margin Call |
| Leerverkauf | Depot ≥ 25.000 € | Leihgebühr, unbegrenztes Risiko |
| Rohstoffe / Gold | Start | Gold physisch oder als ETC, Öl, Kupfer, Agrar über ETCs; Preise kommen aus dem Rohstoffmodell (4.1) |
| Kryptowährungen | Start | Fiktive Coins über eine Kryptobörse, siehe 7.5 |
| Optionen / Optionsscheine | Depot ≥ 10.000 € + Risikoaufklärung | Calls/Puts auf Aktien und Index, siehe 7.6 |
| Immobilien | Eigenkapital ≥ 10 % des Kaufpreises | Eigene Anlageklasse, siehe Abschnitt 8.7 |

### 7.2 Kursbildung: agentenbasiertes Modell

Für jede Aktie gilt pro Handelstag:

**1. Fairer Wert (Fundamentalwert)**
```
FV = FCF_erwartet · (1 + g) / (r − g)
r  = Leitzins + Marktrisikoprämie (~5 %) · Beta + Firmenrisiko (Verschuldung)
g  = erwartetes langfristiges Wachstum (aus Umsatztrend, F&E, Branche), Obergrenze r − 1 %
```
Als Plausibilitätsanker dient zusätzlich `FV_KGV = EPS · Branchen-KGV`; gemischt wird je nach Datenlage.

**2. Marktteilnehmer (KI-Händlertypen) und ihre Nettonachfrage**
| Typ | Verhalten | Nachfrage-Term |
|---|---|---|
| Fundamentalisten | Kaufen unter, verkaufen über dem fairen Wert | `α · ln(FV / P)` |
| Trendfolger | Folgen dem Momentum | `β · Rendite der letzten 20 Tage` |
| Rauschhändler | Zufällig, stimmungsabhängig | `σ_noise · ε` |
| Stimmung | Marktweite Gier/Angst, News | `γ · Sentiment` |
| **Spieler und KI-Investoren** | Konkrete Orders | `Ordervolumen / Liquidität` |

**3. Preisänderung**
```
Δ ln P = λ · (Nettonachfrage) / Liquidität + σ_basis · ε
```
- **Liquidität** wächst mit der Marktkapitalisierung und dem Free Float. Kleine Werte sind illiquide.
- **Wichtig für Übernahmen:** Große Käufe treiben den Kurs spürbar. Wer heimlich anschleichen will, muss über Wochen in kleinen Tranchen kaufen.
- Ereignisse wie Quartalszahlen (Abweichung von der Erwartung), Dividendenkürzungen oder Skandale verursachen Kurssprünge.

**4. Erwartungsmanagement**
- Analysten-KI bildet einen Konsens für Umsatz und Gewinn
- Die Kursreaktion auf Quartalszahlen hängt vom **Überraschungsmoment** ab, nicht vom absoluten Wert

### 7.3 Orders
- Market, Limit, Stop-Loss, Stop-Limit; Gültigkeit Tag oder bis auf Widerruf
- **Geld-Brief-Spanne** abhängig von der Liquidität (Blue Chip 0,05 %, Nebenwert bis 2 %)
- Teilausführungen bei großen Orders in illiquiden Werten

### 7.4 Kapitalmaßnahmen
Dividenden (Ex-Tag-Abschlag), Kapitalerhöhungen (Verwässerung, Bezugsrechte), Aktienrückkäufe, Splits, IPOs, Delisting.

### 7.5 Kryptowährungen
- 5–10 fiktive Coins mit **sehr hoher Volatilität** (60–120 % p. a.) und ohne Fundamentalwert
- Kurs wird stark von Stimmung, Trendfolgern und „Hype-Ereignissen“ getrieben; **Blasen und Crashs** (−70 % und mehr) sind eingeplant
- Coins können neu entstehen und wertlos werden (Projekt aufgegeben, Börsenpleite)
- Handel rund um die Uhr, auch am Wochenende
- Gebühren 0,1–1,5 % je nach Börse; Risiko eines **Börsen-Hacks** (Verwahrung auf der Börse vs. eigene Wallet)
- Korrelation mit der allgemeinen Risikobereitschaft am Aktienmarkt

### 7.6 Optionen und Optionsscheine
- Calls und Puts auf ausgewählte Aktien und den Leitindex, verschiedene Basispreise und Laufzeiten
- Preisbildung per **Black-Scholes** mit impliziter Volatilität (aus der historischen Volatilität plus Stimmungsaufschlag)
- Optionsscheine von Emissionsbanken mit Aufschlag/Spread; Totalverlust bei Verfall aus dem Geld
- Ab Ebene 3 interessant als Werkzeug: Anschleichen an Übernahmeziele (in der Realität durch Meldepflichten für Instrumente begrenzt, im Spiel abgebildet)

---

## 8. Ebene 1: Privatperson (Start)

### 8.1 Startsituation
| Posten | Wert |
|---|---|
| Alter | 22 Jahre |
| Konsumkredit | **1.000 €**, 9,9 % eff. p. a., 24 Monate → Rate ≈ 46 € |
| Girokonto | 1.000 € (Kreditauszahlung) |
| Job | Angestellter, ≈ 2.400 € brutto ≈ 1.650 € netto |
| Fixkosten | Miete, Versicherung, Lebenshaltung ≈ 1.450 €/Monat |
| Monatlicher Überschuss | ≈ 150 € nach Kreditrate |
| Bonität | 85 von 100 (gut, aber keine Historie) |

> **Begründung für den Job:** Ohne Einkommen wäre der Kredit nach einer einzigen schlechten Investition nicht mehr bedienbar. Der kleine Überschuss gibt dem frühen Spiel einen Rhythmus: Sparen, investieren, Kredit tilgen. Später kann der Spieler kündigen, wenn Kapitalerträge oder eigene Firmen ihn tragen. Die Startbedingungen sind auf allen Schwierigkeitsgraden gleich (siehe Abschnitt 15).

> **Privatleben ist bewusst abstrahiert:** Fixkosten sind ein Posten, der mit der Inflation steigt. Dazu kommen gelegentliche Lebensereignisse (Abschnitt 10). Wohnung, Auto oder Familie werden nicht einzeln simuliert. Einzige Ausnahme: Eine selbst gekaufte Immobilie kann als Eigenheim genutzt werden und ersetzt dann die Miete.

### 8.2 Kreditrechnung (Annuität)
```
Rate = K · q^n · (q − 1) / (q^n − 1),   q = 1 + Monatszins
```
- Sondertilgung ist kostenlos möglich (beim Konsumkredit gesetzlich mit Vorfälligkeitsentschädigung ≤ 1 %, im Spiel umgesetzt)
- **Verzug:** Mahngebühr → negativer Bonitätseintrag → Kündigung des Kredits nach 2 verpassten Raten → Inkasso → Privatinsolvenz

### 8.3 Bonitätsscore (0–100)
Er beeinflusst Kreditzins, Kreditrahmen und die Margin-Freigabe.

| Faktor | Wirkung |
|---|---|
| Pünktliche Zahlungen | + langsam steigend |
| Zahlungsverzug | − stark, langer Nachhall (3 Jahre) |
| Verschuldungsquote (Schulden / Einkommen) | − bei hoher Quote |
| Vermögen | + |
| Kredithistorie (Dauer) | + |

Kreditzins = Basiszins (Leitzins + 2 %) + Risikoaufschlag(Bonität), z. B. 3 % bis 15 %.

### 8.4 Steuern (Privatperson)
- **Abgeltungssteuer** 25 % + Soli 5,5 % darauf = 26,375 % (Kirchensteuer optional)
- **Sparerpauschbetrag** 1.000 € p. a. (Freistellungsauftrag)
- **Verlustverrechnungstöpfe:** Aktienverluste nur mit Aktiengewinnen verrechenbar; sonstiger Topf getrennt; Verlustvortrag ins Folgejahr
- **Vorabpauschale** bei thesaurierenden ETFs (Ausbaustufe)
- **Krypto und physisches Gold:** privates Veräußerungsgeschäft; nach 1 Jahr Haltedauer steuerfrei, davor zum persönlichen Einkommensteuersatz (Freigrenze 1.000 € p. a.)
- **Optionen/Termingeschäfte:** Abgeltungssteuer, eigener Verlusttopf
- Lohnsteuer ist im Netto enthalten (vereinfachte Tarifformel)
- Alle Steuersätze und Freibeträge stehen in einer Konfigurationsdatei und sind pro Spieljahr veränderbar (Steuerreform-Ereignisse)

### 8.5 Broker
| Broker | Gebühr | Besonderheit |
|---|---|---|
| Neobroker | 1 € pauschal | Nur Hauptbörse, etwas schlechtere Kurse |
| Onlinebroker | 4,90 € + 0,25 % (max. 59 €) | Alle Börsenplätze, Limits kostenlos |
| Hausbank | 9,90 € + 1 % | Teuer, dafür Beratung (Tipps mit Qualitätsschwankung) |

### 8.6 Informationsquellen
- Nachrichtenticker mit Firmen-, Branchen- und Makronews
- Firmenprofile mit Bilanzhistorie, Kennzahlen und Charts
- Analystenmeinungen (können falsch liegen)
- **Börsenbriefe/Gerüchte:** kostenpflichtig, mit schwankender Verlässlichkeit
- **Insiderhandel** ist verboten. Ein Ausbau als riskante Option mit Ermittlungsrisiko ist denkbar.

### 8.7 Immobilien
Immobilien sind ein zweiter, ruhigerer Aufstiegsweg neben der Börse: Sie haben einen Hebel durch die Finanzierung und bringen stetige Mieteinnahmen, sind aber illiquide.

**Immobilienmarkt**
- Objekte in mehreren fiktiven Städten/Lagen: Wohnung, Mehrfamilienhaus, Gewerbeimmobilie (Gewerbe auch als Standort für eigene Firmen nutzbar)
- Preis je m² folgt Lage, Zinsniveau (hohe Zinsen → fallende Preise), Einkommen und Bevölkerungsentwicklung; träge, mit seltenen Preisblasen
- Objektmerkmale: Größe, Baujahr, Zustand, Energieeffizienz, Mietniveau

**Kauf**
| Kaufnebenkosten | Wert |
|---|---|
| Grunderwerbsteuer | 3,5–6,5 % je Region |
| Notar und Grundbuch | ≈ 2 % |
| Makler | 0–3,57 % je Objekt |

**Finanzierung**
- Annuitätendarlehen mit **Zinsbindung** (5/10/15/20 Jahre); Zins abhängig von Leitzins-Erwartung, Beleihungsauslauf und Bonität
- Bank verlangt in der Regel Eigenkapital für mindestens die Nebenkosten; Vollfinanzierung nur mit sehr guter Bonität und höherem Zins
- Anschlussfinanzierung nach Ende der Zinsbindung zum dann aktuellen Zins (Zinsänderungsrisiko)

**Vermietung**
- Mieter suchen, Leerstand, Mietausfall, Mieterhöhungen im Rahmen von Mietspiegel und Kappungsgrenze
- Instandhaltungsrücklage, Sanierungen erhöhen Zustand und Miete
- **Steuer:** Mieteinnahmen minus Werbungskosten (Zinsen, Instandhaltung, AfA 2 % bzw. 3 % bei Neubau) unterliegen der Einkommensteuer; Verlust ist mit anderem Einkommen verrechenbar
- **Verkauf:** nach 10 Jahren Haltedauer privat steuerfrei, sonst Spekulationsgewinn
- Über eine GmbH gehalten gilt die erweiterte Gewerbesteuerkürzung (Ebene 3)

---

## 9. Aufstiegspfade

### 9.1 Ebene 2: Kleingewerbe / Einzelunternehmen
**Freischaltung:** Gewerbeanmeldung (Gebühr ≈ 30 €) und ausreichend Startkapital.

- **Geschäftsideen zum Start:** Kiosk/Späti, Onlineshop (Handelsware), Foodtruck, Reparaturservice, kleiner Gastronomiebetrieb
- Volle persönliche Haftung, das Privatvermögen ist im Risiko
- **Steuern:** Einkommensteuer (progressiver Tarif, Gewinn wird zum Einkommen addiert), Gewerbesteuer (Freibetrag 24.500 €, Hebesatz je Stadt, teilweise auf die ESt anrechenbar), Umsatzsteuer 19 %/7 % mit **Kleinunternehmerregelung** (Vorjahr ≤ 25.000 €, laufendes Jahr ≤ 100.000 €)
- Gründerkredit von einer Förderbank (zinsgünstig, mit Businessplan-Prüfung)
- Mitarbeiter: Minijob, Teilzeit, Vollzeit mit Sozialabgaben

### 9.2 Ebene 3: Kapitalgesellschaft
| Rechtsform | Mindestkapital | Eigenschaft |
|---|---|---|
| UG (haftungsbeschränkt) | 1 € | 25 % des Gewinns muss in Rücklage, bis 25.000 € erreicht |
| GmbH | 25.000 € | Standard, Haftung beschränkt |
| AG | 50.000 € | Voraussetzung für den Börsengang |

- **Körperschaftsteuer** 15 % + Soli + Gewerbesteuer ≈ 30 % gesamt
- Gewinnausschüttung an den Spieler wird privat noch einmal mit Abgeltungssteuer besteuert (Teileinkünfteverfahren als Option)
- **Holding-Struktur:** Eine GmbH hält Beteiligungen, Veräußerungsgewinne sind zu 95 % steuerfrei. Das ist der realistische Weg, auf dem Großinvestoren arbeiten. Ab hier wird die Holding das zentrale Werkzeug.
- Firmenkredite hängen von der Firmenbonität ab, nicht von der des Spielers (persönliche Bürgschaft ist optional und erhöht den Kreditrahmen)
- **IPO:** Emissionsbank, Bookbuilding, Free Float, laufende Berichtspflichten. Danach können auch Gegner die Firma des Spielers übernehmen.

### 9.3 Ebene 4: Übernahmen (Kapitalmarktrecht, an deutsches Recht angelehnt)
| Schwelle | Folge |
|---|---|
| 3 %, 5 %, 10 %, 15 %, 20 %, 25 % | **Meldepflicht.** Die Öffentlichkeit erfährt davon, der Kurs steigt, Gegner werden aufmerksam |
| 25 % + 1 Aktie | Sperrminorität: Satzungsänderungen blockieren |
| **30 %** | **Kontrolle → Pflichtangebot** an alle Aktionäre (Mindestpreis: höchster eigener Kaufpreis der letzten 6 Monate bzw. 3-Monats-Durchschnittskurs) |
| 50 % + 1 | Hauptversammlungsmehrheit: Aufsichtsrat besetzen, Strategie bestimmen |
| 75 % | Beherrschungs- und Gewinnabführungsvertrag möglich (Cash der Tochter nutzen) |
| 90 % / 95 % | **Squeeze-out:** Restaktionäre gegen Abfindung herausdrängen, Delisting |

- **Freiwilliges Übernahmeangebot** mit Prämie; die Annahmequote hängt von der Prämie, der Aktionärsstruktur und der Empfehlung des Vorstands ab
- **Abwehrmaßnahmen der KI:** Weißer Ritter (befreundeter Bieter), Kapitalerhöhung, Kronjuwelen verkaufen, Aktienrückkauf
- **Rivalisierende Investoren-KI** mit eigenem Kapital, die ebenfalls Übernahmen versuchen, auch gegen die Firmen des Spielers
- Übernommene Firmen lassen sich **integrieren** (Synergien, Kosten), **zerschlagen** (Sparten verkaufen) oder **eigenständig weiterführen**

### 9.4 Wettbewerbsrecht (Fusionskontrolle und Missbrauchsaufsicht)
- **Anmeldepflichtige Fusion**, wenn die Umsatzschwellen überschritten werden (konfigurierbar, angelehnt an die echten Schwellen)
- **Vermutung der Marktbeherrschung** ab 40 % Marktanteil eines Unternehmens
- **Prüfung:** Phase 1 (1 Monat) → ggf. Phase 2 (4 Monate) → Freigabe, Freigabe mit Auflagen oder Untersagung
- Die Erfolgschance hängt von der Marktanteilsentwicklung, Markteintrittsbarrieren und der Ausweichmöglichkeit der Kunden ab
- **Missbrauchsaufsicht:** Wer seine beherrschende Stellung nutzt, um Preise stark über die Kosten zu heben, kann Verfahren und Bußgelder (bis 10 % des Umsatzes) auslösen
- **Legale Wege zum Monopol:**
  1. Organisches Wachstum mit besseren Produkten
  2. Konkurrenten durch Preiskampf in die Insolvenz treiben und Insolvenzmasse kaufen (Sanierungsfusion ist oft leichter genehmigungsfähig)
  3. Viele kleine Übernahmen unter den Schwellen
  4. Vertikale Integration (Lieferanten kaufen, Rohstoffe kontrollieren)
- **Lobbyarbeit / politischer Einfluss** als Ausbaustufe mit Skandalrisiko

---

## 10. Ereignisse

| Kategorie | Beispiele |
|---|---|
| Makro | Zinsentscheid, Rezession, Ölpreisschock, Steuerreform, Pandemie-artige Nachfrageschocks |
| Branche | Technologiesprung, Regulierung, Rohstoffknappheit, Modetrend |
| Firma | Gewinnwarnung, Produktrückruf, CEO-Wechsel, Bilanzskandal, Großauftrag, Patent |
| Spieler | Jobangebot, Gehaltserhöhung, Kündigung, unerwartete Ausgabe (Auto kaputt), Erbschaft (selten) |
| Markt | Crash (selten, ausgelöst durch Überbewertung + Schock), Blasenbildung in Trendbranchen |

Ereignisse entstehen bevorzugt **aus dem Zustand der Simulation** (Bilanzskandal wahrscheinlicher bei schwacher Management-Qualität und hohem Verschuldungsgrad) und nicht rein zufällig.

---

## 11. Benutzeroberfläche (Hauptbildschirme)

1. **Übersicht/Dashboard:** Nettovermögen, Konten, Depot-Performance, Termine (nächste Kreditrate, Zinsentscheid), News
2. **Börse:** Kursliste mit Filtern, Kurschart (Linie/Kerzen, 1T–10J, Indikatoren), Orderformular, Orderbuch-Tiefe vereinfacht
3. **Firmenprofil:** Kennzahlen, Bilanz/GuV/Cashflow (10 Jahre), Aktionärsstruktur, Marktanteile, News
4. **Depot:** Positionen, Einstandskurse, realisierte/unrealisierte Gewinne, Steuertöpfe
5. **Bank:** Kredite, Bonität, Tagesgeld, Kreditanträge
6. **Unternehmen** (ab Ebene 2): Standorte, Produkte, Personal, Finanzen
7. **Märkte:** Branchenübersicht, Marktanteile, Preisentwicklung
8. **Statistik:** Makrodaten, Index, Zinskurve

Stil: Klar und datenorientiert (Terminal/Finanzsoftware-Optik), Dark Mode als Standard, alle Tabellen sortierbar, Tooltips erklären jede Kennzahl, damit das Spiel auch lehrreich ist.

---

## 12. Technische Architektur

### 12.1 Plattform
- **Godot 4.x**, GDScript; Export als Windows-.exe
- Auflösung 1920×1080, skalierbar

### 12.2 Strikte Trennung von Simulation und Darstellung
```
aufstieg/
├─ sim/            # Reine Simulationslogik, keine Nodes, nur RefCounted-Klassen
│  ├─ world.gd         # Zeit, Tick-Schleife, Ereignis-Bus
│  ├─ country.gd       # Land: Währung, Steuerparameter, Zentralbank (vorbereitet für mehrere Länder)
│  ├─ macro.gd         # Konjunktur, Inflation, Leitzins
│  ├─ market.gd        # Produktmärkte, Nachfrage
│  ├─ company.gd       # Firma inkl. Buchhaltung
│  ├─ company_ai.gd    # Strategie-KI
│  ├─ exchange.gd      # Börse, Kursbildung, Orders
│  ├─ instruments/     # Anleihen, ETFs, Rohstoffe, Krypto, Optionen
│  ├─ real_estate_market.gd, property.gd, re_portfolio.gd  # Immobilienmarkt, Objekte, Bestand des Spielers
│  ├─ enterprise.gd, business.gd  # Einzelunternehmen und Betriebe (Ebene 2)
│  ├─ player.gd        # Spieler, Konten, Depot
│  ├─ bank.gd          # Kredite, Bonität
│  ├─ tax.gd           # Steuerberechnung
│  └─ regulator.gd     # Meldepflichten, Kartellamt
├─ data/           # JSON: Branchen, Produkte, Startfirmen, Steuerparameter
├─ ui/             # Szenen und Steuerelemente, lesen nur aus sim/
├─ tests/          # Headless-Tests und Balancing-Läufe
└─ DESIGN.md
```

### 12.3 Prinzipien
- **Deterministisch:** ein zentraler RNG mit Seed. Gleicher Seed und gleiche Spielerentscheidungen ergeben dieselbe Welt, das macht Fehler reproduzierbar.
- **Headless-Balancing:** Skripte simulieren 50 Spieljahre ohne UI und geben Statistiken aus (Kursverteilungen, Insolvenzraten, Index-Rendite ~7 % p. a. als Zielwert).
- **Geld als Ganzzahl in Cent** (int64), um Rundungsfehler zu vermeiden.
- **Speichern/Laden** als JSON (versioniert), Autosave monatlich.
- **Performance:** ca. 50–200 Firmen, tägliche Kursberechnung, operative Firmensimulation und Buchhaltung monatlich, KI-Entscheidungen quartalsweise. M1 rechnet 40 Spieljahre mit 25 Firmen in ca. 1,5 s.

---

## 13. Balancing-Zielwerte (für die Kalibrierung)

| Größe | Ziel |
|---|---|
| Leitindex langfristig | ≈ 6–8 % p. a. inkl. Dividenden |
| Jahresvolatilität Index | ≈ 15–20 % |
| Einzelaktien-Volatilität | 20–60 % je nach Branche und Größe |
| Crash (> 30 % Indexverlust) | etwa 1× pro 10–15 Jahre |
| Firmeninsolvenzen | 1–3 % der Firmen p. a. |
| Inflation | Ø 2 %, Schwankung 0–6 % |
| Frühes Spiel | Kredit ist bei solider Strategie in 6–12 Monaten tilgbar |
| Erste Firma (Ebene 2) | realistisch nach 1–3 Spieljahren |
| Monopol | erfahrene Spieler nach 25–40 Spieljahren |
| Immobilienpreise | ≈ Inflation + 1 % p. a., Rückgänge 10–20 % bei Zinsanstieg, selten Blasen |
| Vermietete Wohnung mit Kredit | Eigenkapitalrendite ≈ 4–6 % p. a. vor Steuern, selten negativ |
| Kleingewerbe (Inhaber in Vollzeit) | ab Jahr 3 ≈ 25–55 T€ Gewinn p. a. vor Steuern, schlechte Standorte im Minus, Jahr 1 mit Anlaufverlusten |

---

## 14. Entwicklungs-Roadmap

| Meilenstein | Inhalt | Ergebnis |
|---|---|---|
| **M1 Kernsimulation** ✅ | Zeit, Makro, 5 Branchen, ~25 KI-Firmen (vereinfacht operativ), Buchhaltung, Kursbildung | Headless-Lauf über 20 Jahre mit plausiblen Zahlen |
| **M2 Spielbar Ebene 1** ✅ | Spieler, Bank, Kredit, Bonität, Broker, Orders, Steuern, Basis-UI (Dashboard, Kursliste, Chart, Firmenprofil, Depot), Speichern | Erstes spielbares Spiel |
| **M3 Tiefe Börse** ✅ | Anleihen, ETFs, Rohstoffe/Gold, Krypto, Optionen, Margin, Leerverkauf, Kapitalmaßnahmen, Analysten, News-System | Langzeitmotivation Ebene 1 |
| **M3b Immobilien** ✅ | Immobilienmarkt, Kauf, Finanzierung mit Zinsbindung, Vermietung, Steuern | Zweiter Aufstiegsweg |
| **M4 Ebene 2** ✅ | Gewerbe, kleines Geschäft, Personal, ESt/GewSt/USt | Unternehmer-Pfad |
| **M5 Ebene 3** | GmbH/AG, Fabriken, Lieferkette, F&E, Marketing, IPO, Holding | Volles Unternehmensspiel |
| **M6 Ebene 4** | Meldeschwellen, Übernahmeangebote, Abwehr, Rivalen-KI, Kartellamt | Endgame, Siegbedingung |
| **M7 Feinschliff** | Balancing, Tutorial, Szenarien, Grafik, Sound | Release-Kandidat |

### 14.1 Stand M1 (29.11.2026)
Ergebnis von 20 Welten mit je 40 Jahren (`--years=40 --seed=1 --seeds=10` und `--seed=101 --seeds=10`):

| Größe | Ergebnis | Ziel | Bewertung |
|---|---|---|---|
| Gesamtrendite Index p. a. | 8,0 % (6,7–8,9) | 6–8 % | ✅ obere Grenze |
| Volatilität Index | 16,5 % | 15–20 % | ✅ |
| Crashs > 30 % | 4,1 je 40 Jahre (≈ 1 je 10 J.) | ~1 je 10–15 J. | ✅ untere Grenze (real seit 1987: ~4) |
| Max. Drawdown Ø | −47 % | – | realistisch |
| Inflation Ø | 2,1 % (Jahreswerte ~0–4 %) | Ø 2 %, 0–6 % | ✅ |
| Rezessionen | ~5 je 40 Jahre | – | realistisch |
| Einzelaktien-Volatilität | 21–40 % je Branche | 20–60 % | ✅ |
| Firmeninsolvenzen | 1,1 % p. a. (0,7–1,9) | 1–3 % | ✅ |
| Bilanzgleichung | 0 Cent Abweichung | exakt | ✅ |

Treiber für Insolvenzen: firmenspezifische Rückschläge (~5 % je Firma und Jahr, bei schwachem Management häufiger: Rückruf, verpasster Technologiesprung, verlorener Großkunde, Fehlinvestition), Kreditklemme im Abschwung (Kreditrahmen bis −30 %) und Covenants (Linie > 130 % des Rahmens wird mit 3 % pro Monat fällig gestellt).

Umgesetzte Vereinfachungen gegenüber dem Design:
- Operative Simulation monatlich statt wöchentlich
- Ein Produktmarkt je Branche, keine Lieferketten zwischen Firmen
- Rohstoffe werden über einen gleitenden Vertragspreis eingekauft (Absicherung)
- Einbehaltene Gewinne erzeugen kein zusätzliches Wachstum; Überschussliquidität wird ausgeschüttet
- Firmenkurse: fairer Wert nur aus veröffentlichten Berichten, langfristiger Zins = 30 % Leitzins + 70 % neutraler Zins + 1 % Laufzeitprämie, Risikoprämie 5,8 % × Beta
- Bewertung mit normalisiertem Gewinn: 60 % geglätteter Jahresgewinn + 40 % Dreijahresschnitt (Analysten schauen durch den Zyklus)
- Crash-Dämpfung: Rückkehr zum fairen Wert 1,4 % je Handelstag, Marktstimmung σ 5 %, Stimmungsstoß bei Rezessionsbeginn −6 %, Panikphasen seltener (~1 je 25 J.) und schwächer (−12 bis −22 % Stimmung)

Zerlegung der Crashs vor der Dämpfung: etwa die Hälfte war fundamental (Gewinne −25 bis −60 %), die andere Hälfte reine Stimmung (fairer Wert nur −0 bis −12 %). Nach der Dämpfung überwiegen die fundamentalen Crashs.

Behobener Fehler beim Balancing: Der Index war über den aktuellen statt den Vortageskurs verkettet, dadurch fehlten Kurssprünge bei Quartalszahlen (−1,5 %-Punkte p. a.).

Offene Punkte für später: Aktienrückkäufe als Alternative zur Sonderdividende; Insolvenzverfahren mit Sanierung statt sofortiger Auflösung (Kauf aus der Insolvenzmasse, siehe §9.4).

### 14.2 Stand M2 (29.11.2026)
Spielbar: Hauptmenü, neues Spiel (Name, Seed), Zeitsteuerung (Pause, 1×, 3×, 10×, 40× Tage/s, Leertaste, Tasten 1–5), Auto-Pause bei wichtigen Meldungen.

| Bereich | Umgesetzt |
|---|---|
| Spielfigur | Start mit 22, Job 2.400 € brutto (Netto nach Einkommensteuertarif und Sozialabgaben ≈ 1.709 €), Fixkosten 1.520 €, beide mit Lohn- bzw. Preisindex fortgeschrieben |
| Bank | Girokonto mit Dispo (1 Nettogehalt, Leitzins + 9 %), Tagesgeld (Leitzins − 0,75 %), Ratenkredite 500–75.000 € / 12–84 Monate mit Haushaltsrechnung (max. 40 % Schuldendienst), Sondertilgung mit Vorfälligkeitsentschädigung |
| Bonität | 0–100, steigt mit pünktlichen Raten, fällt bei geplatzten Raten (−12), Kündigung (−25), Pfändung (−20), Dispo am Limit |
| Zahlungsausfall | 2 geplatzte Raten → Kündigung, nach 3 Monaten Rückstand Pfändung (Tagesgeld, Aktien), ohne Vermögen Privatinsolvenz = Spielende |
| Depot | 3 Broker (Neo 1 €, Online 4,90 € + 0,25 %, Hausbank 9,90 € + 1 %), Market-, Limit- und Stopp-Orders, Tages- oder Jahresgültigkeit, Spread und Kurseinfluss, FIFO-Einstand, Ausbuchung bei Insolvenz |
| Steuern | Abgeltungssteuer 26,375 %, Freistellungsauftrag bis 1.000 €, Aktienverlusttopf und allgemeiner Verlusttopf, Jahressteuerbescheinigung |
| Lebensereignisse | Werkstatt, Zahnarzt, Haushaltsgeräte, Nachzahlung, Prämie, Gehaltserhöhung, Erbschaft, Jobverlust (in Rezessionen 4× häufiger) mit Arbeitslosengeld 60 % für 12 Monate, danach Grundsicherung |
| Oberfläche | Übersicht, Börse (sortier-/filterbar), Firmenprofil mit Chart und Ordermaske, Depot, Bank & Job, Nachrichten |
| Speichern | Per Wiederholung: Seed + Spieleraktionen; Laden rechnet die Welt nach (deterministisch). Jährlicher Autosave. Spielstände gelten nur für dieselbe Spielversion. |

Offen für später: echter Snapshot-Spielstand (versionsunabhängig), Kirchensteuer, Tutorial.

### 14.3 Stand M3 (29.11.2026)
Alle Anlageklassen sind handelbar (Börse → Reiter je Anlageklasse, Detailseite mit Chart, Eckdaten und Ordermaske).

| Bereich | Umgesetzt |
|---|---|
| ETFs | NLX-ETF (TER 0,10 %) und 5 Branchen-ETFs (TER 0,35 %), ausschüttend (vierteljährlich, die meisten Dividenden fallen im Frühjahr an), Korb folgt dem Index exakt, Teilfreistellung 30 % |
| Anleihen | Staatsanleihen 2/5/10/30 Jahre und Unternehmensanleihen der 6 größten Firmen; Zinskurve aus Leitzins, neutralem Zins und Laufzeitprämie mit schwankender Zinserwartung; jährliche Kupons, Stückzinsen, Clean-/Dirty-Kurs, Rückzahlung, Neuemission; Ausfall bei Insolvenz mit 35 % Quote |
| Rohstoffe | Gold-ETC (physisch, nach 1 Jahr steuerfrei, sicherer Hafen), Öl/Gas, Industriemetalle, Agrar (Terminkontrakte mit Rollverlusten) – folgen den Rohstoffpreisen der Volkswirtschaft |
| Krypto | 6 fiktive Coins (neue kommen, wertlose werden eingestellt), Phasen ruhig/Hype/Crash (verdeckt, sichtbar nur die Stimmung), Handel rund um die Uhr, 0,5 % Börsengebühr, Hackerangriffe (eigene Wallet schützt), Steuer: privates Veräußerungsgeschäft mit persönlichem Steuersatz, Freigrenze 1.000 €, nach 1 Jahr steuerfrei |
| Optionsscheine | Calls/Puts auf NLX und die 4 größten Aktien, Basispreise 90/100/110 %, quartalsweise neue Serien (6 Monate), Black-Scholes mit impliziter Volatilität, Hebel (Omega), Barausgleich bei Fälligkeit |
| Wertpapierkredit | ab 5.000 € Depot und Bonität 70; Beleihungswerte je Anlageklasse (Aktien 40–60 %, ETFs 70 %, Staatsanleihen 80 %, Gold 50 %, Krypto/Optionsscheine 0 %), Zins Leitzins + 3 %, Nachschussforderung und Zwangsglattstellung nach 3 Handelstagen, ungedeckte Restschuld geht aufs Girokonto |
| Leerverkauf | Aktien und ETFs, ab 25.000 € Nettovermögen, Erlös als Sicherheit gesperrt, Sicherheiten 130 %, Leihgebühr 1,5–4 % p. a., Dividendenausgleich |
| Kapitalmaßnahmen | Aktiensplits ab 500 € Kurs (Historie wird angepasst), Aktienrückkäufe aus Überschussliquidität, Kapitalerhöhungen in der Krise mit 25 % Abschlag statt Insolvenz (Bezugsrechte werden für den Spieler verkauft) |
| Analysten | Empfehlung, Kursziel und Stimmenverteilung je Aktie; jeder Analyst irrt mit eigenem Fehler |
| Steuern | Fünf Steuerarten: Aktien (Aktientopf), Fonds (Teilfreistellung), Sonstige und Termingeschäfte (allgemeiner Topf), private Veräußerungsgeschäfte (Jahressteuerbescheid) |
| Spielstart | Dividenden für das Geschäftsjahr vor Spielbeginn werden im Frühjahr gezahlt (sonst ein Jahr ohne Dividenden) |

Balancing unverändert im Ziel (10 Welten × 40 Jahre): Rendite 7,9 %, Volatilität 16,6 %, 3,5 Crashs, Insolvenzen 1,1 % p. a. Tests: 42 Spieler- und 119 Marktprüfungen.

Vereinfachungen: keine Vorabpauschale für ETFs, Optionsscheine nur als Kauf (kein Stillhaltergeschäft), keine Wechselkurse, keine Börsenbriefe/Bankberatung.

### 14.4 Stand M3b Immobilien (29.11.2026)
Neuer Bildschirm „Immobilien“: Märkte, Bauzinsen, Preisverlauf je Stadt, Angebote mit Finanzierungsrechner, eigene Objekte mit Verwaltung, Steuerübersicht.

| Bereich | Umgesetzt |
|---|---|
| Markt | 4 Städte (Hafenstadt, Bergau, Neustadt, Altheim) mit eigener Miete, Bruttorendite 4,0–6,1 %, Grunderwerbsteuer 3,5–6,5 %, Bevölkerungstrend, Leerstand, Mietpreisbremse. Marktmiete folgt Löhnen und Bevölkerung; fairer Preis = Miete · 12 / Rendite, die Rendite steigt mit 0,35 × Abweichung des 10-jährigen Staatsanleihezinses. Tatsächlicher Preis träge (3,5 % Anpassung je Monat, 60 % Schwung) mit seltenen Blasen (24–48 Monate). Mietspiegel = gleitender Schnitt der Neuvertragsmieten (≈ 6 Jahre) |
| Objekte | Eigentumswohnung, Mehrfamilienhaus (mehrere Einheiten), Gewerbe (höhere Rendite, langsamere Vermietung, Ausfälle in Rezessionen, Indexmiete). Merkmale: Fläche, Baujahr, Zustand, Energieklasse A–H, Mieter und Ist-Miete. 16 Angebote, laufend neue, teils über, teils unter Marktwert (Notverkäufe) |
| Kauf | Grunderwerbsteuer, Notar/Grundbuch 2 %, Makler 0–5,95 %. Angebote unter dem Angebotspreis möglich (verdeckte Schmerzgrenze, höchstens 3 Versuche) |
| Finanzierung | Annuitätendarlehen, Zinsbindung 5/10/15/20 Jahre, Tilgung 1–4 %; Zins = Staatsanleihe der Laufzeit + 1 % + Aufschlag nach Beleihungsauslauf und Bonität. Bank verlangt Eigenkapital für die Nebenkosten (Vollfinanzierung nur ab Bonität 90 mit Job), Haushaltsrechnung mit 75 % der Mieten bzw. entfallender eigener Miete. 5 % Sondertilgung pro Jahr, Vorfälligkeitsentschädigung bei Verkauf in der Zinsbindung (keine nach 10 Jahren), Anschlussfinanzierung zum dann gültigen Zins, Zwangsversteigerung nach 3 geplatzten Raten (65–80 % des Werts, Restschuld sofort fällig) |
| Vermietung | Mieterwechsel, Leerstand je Stadt, Mietausfall mit Räumung, Neuvermietung zu 90/100/110 % der Marktmiete (Mietpreisbremse: höchstens 110 % Mietspiegel in angespannten Städten), Mieterhöhung bis Mietspiegel mit Kappungsgrenze 15/20 % in 3 Jahren und 15 Monaten Abstand (auf Wunsch automatisch durch die Hausverwaltung) |
| Bewirtschaftung | Instandhaltung nach Alter, Verwaltung je Einheit, Nebenkosten bei Leerstand, Schäden (Wasser, Heizung, Dach), langsame Alterung; Sanierung hebt Zustand und Energieklasse, Modernisierungsumlage 8 % (max. 3 €/m²) |
| Eigenheim | Eigentumswohnung selbst nutzen: Die eigene Miete (650 € in den Fixkosten) entfällt |
| Steuern | Einkünfte aus Vermietung: Mieten − Schuldzinsen − Kosten − AfA (2 %, 2,5 % vor 1925, 3 % ab 2023 auf den Gebäudeanteil 60–80 % der Anschaffungskosten); anschaffungsnahe Herstellungskosten (> 15 % in 3 Jahren) werden abgeschrieben. Gemeinsamer Einkommensteuerbescheid mit Lohn und privaten Veräußerungen, Verluste mindern die Lohnsteuer (Erstattung), Verlustvortrag. Verkauf unter 10 Jahren: privates Veräußerungsgeschäft (Gewinn nach AfA-Kürzung), bei Eigennutzung im Verkaufsjahr und den zwei Vorjahren steuerfrei |
| Verkauf | Inserieren mit Wunschpreis (Verkaufschance je Monat nach Preis/Marktwert, Markttrend und Objektart) oder Sofortverkauf an Investor für 82 % |

Balancing (`tests/test_realestate.gd -- --market-only`, 6 Welten × 40 Jahre): Preise +3,1 % p. a., Mieten +3,1 %, Schwankung 4,4 % p. a., größter Rückgang Ø −11 % (schlimmster −17 %), Korrelation Zinsänderung/Preisänderung −0,31. Musterinvestition (`tests/re_balance.gd`: vermietete Wohnung, 20 % + Nebenkosten Eigenkapital, 10 Jahre): Eigenkapitalrendite vor Steuern 4,5–5,5 % p. a. je Stadt, in allen 32 Läufen positiv. Börsen-Balancing unverändert (eigener Zufallsgenerator). Tests: 45 Immobilienprüfungen. SAVE_VERSION 4.

Vereinfachungen: keine Grundsteuer (umlegbar), kein gewerblicher Grundstückshandel (3-Objekt-Grenze), kein Eigenbedarf (Einzug nur in leere Wohnung), Gewerbeimmobilien noch nicht als Firmenstandort nutzbar (kommt mit Ebene 3).

### 14.5 Stand M4 Ebene 2 – Kleingewerbe (29.11.2026)
Neuer Bildschirm „Gewerbe“: Gründung mit Businessplan und Ideenvergleich, Geschäftskonto, Steuern, Betriebe mit Steuerung und Personal.

| Bereich | Umgesetzt |
|---|---|
| Geschäftsideen | Kiosk, Onlineshop, Foodtruck, Reparaturservice, Café – je mit Einrichtung (AfA), Warenbestand, Erlaubnis, Miete, Öffnungszeiten, Personalbedarf, Bon, Wareneinsatz, Umsatzsteuersatz, Preiselastizität, Konjunktur- und Saisonverlauf, Marketingwirkung und typischen Ereignissen |
| Standort | 4 Städte mit Laufkundschaft, Mietniveau und Gewerbesteuer-Hebesatz (350–470 %); der Onlineshop verkauft landesweit |
| Nachfrage | Basis × Stadt × Saison × Konjunktur × Preis^−Elastizität × Qualität × Ruf × Marketing × Wettbewerb × Öffnungszeit-Abdeckung; bedient wird höchstens die Kapazität (Arbeitsstunden × Kunden je Stunde × Eignung). Ruf baut sich in ca. einem Jahr auf und leidet unter Wartezeiten, hohen Preisen und Schließungen |
| Inhaber | Mit Job nebenberuflich 40 Std./Monat, ohne Job 200 Std./Monat in einem Betrieb seiner Wahl. Selbstständige suchen keinen Job |
| Personal | Minijob (633 €-Grenze, 31 % Pauschalabgaben), Teilzeit, Vollzeit (22,5 % Arbeitgeberanteil), Mindestlohn 14,60 € mit Lohnindex, Fachkräfte +35 %, Aufschlag bei knappem Arbeitsmarkt; Kündigungen der Kräfte (häufiger bei Vollbeschäftigung), automatische Nachbesetzung (abschaltbar), Anzeige- und Einarbeitungskosten, eigene Kündigung mit einem Monatslohn |
| Steuerung | Preisniveau 70–150 %, Marketingbudget, Modernisierung (Ausstattung altert), Mitarbeit des Inhabers, Verkauf (3 × Gewinn nach Unternehmerlohn + 70 % Buchwert, ab 6 Monaten) oder Schließung |
| Finanzen | Geschäftskonto mit Kontokorrent (halber Monatsumsatz, Leitzins + 7 %); Fehlbeträge darüber gleicht das Girokonto aus (persönliche Haftung). Einlage, Entnahme, Dauerauftrag. Gründerkredit der Förderbank: bis 125.000 €, höchstens 90 % des Bedarfs, Leitzins + 2,5 %, 2 Jahre tilgungsfrei, 8 Jahre Annuität, Businessplan muss die Rate mit 20 % Puffer tragen |
| Businessplan | Investitionsbedarf (Einrichtung, Ware, Gebühren, 3 Monate Anlaufreserve), Personalvorschlag, Prognose Jahr 1 und 3 mit Rufaufbau, Kleinunternehmergrenze und Alterung |
| Steuern | EÜR (Ware und Gebühren sofort, Einrichtung über AfA); Umsatzsteuer 19 %/7 % mit Vorsteuer und Quartals-Voranmeldung, Kleinunternehmerregelung (Vorjahr ≤ 25.000 €, laufendes Jahr ≤ 100.000 €, im Gründungsjahr 25.000 €); Gewerbesteuer (Freibetrag 24.500 €, Messzahl 3,5 %, Hebesatz nach Umsatz zerlegt); Einkommensteuer mit Lohn, Vermietung und Veräußerungen, Anrechnung 4 × Messbetrag (§ 35), Verluste mindern die Lohnsteuer, Vorauszahlungen je Quartal ab 400 € Jahressteuer |
| Soziales | Ohne Job: eigene Kranken- und Pflegeversicherung (20,5 % des Gewinns, Mindest- und Höchstbemessung). Gründungszuschuss aus dem Arbeitslosengeld (6 Monate ALG + 300 €). Grundsicherung nur noch bei Bedürftigkeit (Vermögen unter 15.000 €, kein Gewerbe) |

Balancing (`tests/biz_balance.gd`, je Idee und Stadt 4 Welten × 5 Jahre, Personal laut Plan): Inhaber in Vollzeit ab Jahr 3 ≈ 26–60 T€ Gewinn p. a. (Kiosk 14–38, Onlineshop 26–30, Foodtruck 18–46, Reparatur 49–60, Café −5–34 T€), Jahr 1 mit Anlaufverlusten. Nebenberuflich lohnt sich vor allem der Onlineshop (13–16 T€), Kiosk und Reparatur verlieren mit voller Personalbesetzung Geld. Tests: 57 Gewerbeprüfungen. SAVE_VERSION 5.

Vereinfachungen: ein Produkt je Betrieb, keine Lagerhaltung (Einkauf = Wareneinsatz), keine Gewerbesteuer-Vorauszahlungen und Hinzurechnungen, kein Midijob, keine Rentenversicherung für Selbstständige, Betriebe noch nicht mit den Branchenmärkten der KI-Firmen verbunden (kommt mit Ebene 3).


---

## 15. Grundsatzentscheidungen (geklärt am 29.11.2026)

| Thema | Entscheidung |
|---|---|
| Engine | Godot 4, GDScript |
| Realismusgrad | Sehr realistisch: deutsches Steuer-, Gesellschafts- und Übernahmerecht als Vorbild |
| Spielziel | Monopol / totale Übernahme (Abschnitt 2) |
| Spielwelt | **Zunächst ein fiktives Land.** Mehrere Länder mit Währungen und Wechselkursen sind eine spätere Ausbaustufe. Die Architektur sieht dafür schon jetzt ein `Country`-Objekt vor (Steuerparameter, Währung, Zentralbank), damit der Ausbau ohne Umbau möglich ist. |
| Privatleben | **Abstrahiert:** Fixkosten als ein Posten plus Lebensereignisse (8.1) |
| Anlageklassen | Aktien, ETFs, Anleihen, Tagesgeld, **Immobilien, Rohstoffe/Gold, Kryptowährungen, Optionen/Derivate** (7.1) |
| Schwierigkeitsgrade | Verändern **nur die KI-Stärke** (Entscheidungsqualität von KI-Firmen und rivalisierenden Investoren). Startbedingungen, Kartellamt und Ereignishäufigkeit sind für alle gleich, damit Ergebnisse vergleichbar bleiben. |
| Mehrspieler | **Nur Einzelspieler**: Spieler gegen KI-Firmen und KI-Investoren |

### 15.1 Schwierigkeitsgrade (KI-Stärke)
| Stufe | KI-Firmen | KI-Investoren |
|---|---|---|
| Leicht | Entscheidungen mit großem Rauschen, reagieren spät auf Marktänderungen | Wenige Rivalen, kaum Übernahmeversuche |
| Normal | Solide Strategien, gelegentliche Fehler | Rivalen nutzen Gelegenheiten |
| Schwer | Reagieren schnell, nutzen Preiskampf und Abwehrmaßnahmen konsequent | Aktive Rivalen, greifen auch Spielerfirmen an |
| Experte | Nahezu optimale Entscheidungen innerhalb ihrer Strategie | Rivalen koordinieren sich (Weißer Ritter, Bieterkämpfe) |

Technisch wird die KI-Stärke über **Planungshorizont**, **Rauschen in der Bewertung** und **Reaktionsverzögerung** gesteuert. Die Spielregeln selbst ändern sich nicht.

### 15.2 Noch offen (für spätere Meilensteine)
- Anzahl und Namen der Städte/Regionen, Größe der Bevölkerung
- Tutorial-Konzept (geführtes erstes Spieljahr?)
- Grafikstil im Detail (Ikonografie, Farbpalette)
