class_name Instrument
extends RefCounted
## Gemeinsame Grundlage aller handelbaren Werte: Aktien, ETFs, Anleihen,
## Rohstoff-ETCs, Kryptowährungen und Optionsscheine.
## Preise in Euro je Einheit (float), Mengen als ganze Einheiten.

enum TaxClass {
	AKTIE,     ## Aktien: Aktienverlusttopf
	FONDS,     ## Aktienfonds/ETFs: Teilfreistellung 30 %, allgemeiner Topf
	SONSTIGE,  ## Anleihen, Rohstoff-ETCs: allgemeiner Topf
	PRIVAT,    ## Krypto, physisches Gold: privates Veräußerungsgeschäft, nach 1 Jahr steuerfrei
	TERMIN,    ## Optionsscheine: Termingeschäft, allgemeiner Topf
}

const KIND_NAMES := {"aktie": "Aktie", "etf": "ETF", "anleihe": "Anleihe", "rohstoff": "Rohstoff-ETC",
		"krypto": "Kryptowährung", "optionsschein": "Optionsschein"}

var ticker := ""
var display_name := ""
var kind := "aktie"
var tax_class: int = TaxClass.AKTIE
var price := 1.0
var prev_close := 1.0
var listed := true
var delisting := false
var final_price := 0.0
var closes := PackedFloat32Array()
var close_days := PackedInt32Array()
var collateral_rate := 0.0  ## Beleihungswert für den Wertpapierkredit
var trades_daily := false  ## true: auch an Wochenenden/Feiertagen handelbar (Krypto)
var shortable := false
var unit_label := "Stück"


func title() -> String:
	return display_name


func kind_name() -> String:
	return str(KIND_NAMES.get(kind, kind))


## Halbe Geld-Brief-Spanne als Anteil
func half_spread() -> float:
	return 0.001


## Tägliche Schwankung (für den Markteinfluss)
func daily_vol() -> float:
	return 0.01


## Durchschnittlicher Tagesumsatz in Euro
func adv() -> float:
	return 1e7


func estimate_fill(units: int, is_buy: bool) -> Dictionary:
	var value := units * price
	var impact := StockExchange.IMPACT_Y * daily_vol() * sqrt(value / maxf(adv(), 1.0))
	var sign := 1.0 if is_buy else -1.0
	var avg := price * (1.0 + sign * (half_spread() + impact * 0.5))
	return {"avg_price": avg, "impact_pct": impact * 100.0, "value": avg * units}


## Bleibender Kurseinfluss einer ausgeführten Order (die Hälfte des Einflusses)
func apply_impact(units: int, is_buy: bool) -> void:
	var est := estimate_fill(units, is_buy)
	var impact: float = float(est["impact_pct"]) / 100.0
	price *= exp((1.0 if is_buy else -1.0) * impact * 0.5)


func quote() -> Dictionary:
	var h := half_spread()
	return {"bid": price * (1.0 - h), "ask": price * (1.0 + h), "last": price, "spread_pct": h * 200.0}


func push_close(day: int) -> void:
	closes.append(price)
	close_days.append(day)
	prev_close = price


func day_change_pct() -> float:
	var n := closes.size()
	if n < 2 or closes[n - 2] <= 0.0:
		return 0.0
	return (closes[n - 1] / closes[n - 2] - 1.0) * 100.0


## Veränderung über die letzten n Schlusskurse in Prozent (NAN, wenn zu kurz)
func change_pct(n: int) -> float:
	var c := closes.size()
	if c <= n or closes[c - 1 - n] <= 0.0:
		return NAN
	return (closes[c - 1] / closes[c - 1 - n] - 1.0) * 100.0


## Annualisierte Volatilität der letzten n Schlusskurse
func recent_vol(n: int = 60, per_year: float = 252.0) -> float:
	var c := closes.size()
	if c < 10:
		return 0.0
	var start := maxi(1, c - n)
	var s := 0.0
	var s2 := 0.0
	var cnt := 0
	for i in range(start, c):
		if closes[i - 1] <= 0.0 or closes[i] <= 0.0:
			continue
		var r := log(float(closes[i]) / float(closes[i - 1]))
		s += r
		s2 += r * r
		cnt += 1
	if cnt < 5:
		return 0.0
	var mean := s / cnt
	return sqrt(maxf(s2 / cnt - mean * mean, 0.0) * per_year)


## Kennzahlen für die Detailansicht: Array von [Bezeichnung, Wert]
func info(w: GameWorld) -> Array:
	return []
