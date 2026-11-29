class_name CommodityEtc
extends Instrument
## Rohstoff-ETC. Folgt täglich dem Rohstoffpreis der Volkswirtschaft (monatlicher Anker)
## mit eigenem Tagesrauschen. Terminkontrakte kosten Rollverluste (Contango),
## physisch hinterlegtes Gold Lagerkosten.

var commodity_id := ""
var scale := 1.0
var roll := 0.0  ## jährliche Roll-/Lagerkosten als Anteil
var drag := 1.0
var vol := 0.2
var mood_beta := 0.0  ## Reaktion auf Börsenstimmung (Gold: sicherer Hafen, negativ)
var lp := 0.0
var description := ""


func _init() -> void:
	kind = "rohstoff"
	tax_class = TaxClass.SONSTIGE
	unit_label = "Stück"


func setup(id: String, start_price: float, macro: Macro) -> void:
	commodity_id = id
	lp = log(macro.commodity_index(id))
	scale = start_price / exp(lp)
	price = start_price
	prev_close = price


func half_spread() -> float:
	return 0.001 if commodity_id == "gold" else 0.0025


func daily_vol() -> float:
	return vol / sqrt(252.0)


func adv() -> float:
	return 2e7 if commodity_id == "gold" else 5e6


func apply_impact(_units: int, _is_buy: bool) -> void:
	pass


func step(macro: Macro, mood_change: float, rng: SimRng) -> void:
	var anchor := log(macro.commodity_index(commodity_id))
	lp += 0.04 * (anchor - lp) + rng.normal(0.0, vol / sqrt(252.0)) + mood_beta * mood_change
	drag *= 1.0 - roll / 252.0
	price = scale * exp(lp) * drag


func info(w: GameWorld) -> Array:
	return [
		["Basiswert", description],
		["Roll- bzw. Lagerkosten", Money.pct(roll * 100.0, 2) + " p. a."],
		["Steuer", "privates Veräußerungsgeschäft – nach 1 Jahr steuerfrei" if tax_class == TaxClass.PRIVAT else "Abgeltungssteuer (allgemeiner Topf)"],
		["Beleihungswert", Money.pct(collateral_rate * 100.0, 0)],
		["Volatilität (60 T.)", Money.pct(recent_vol(60) * 100.0, 1)],
		["Veränderung 1 Jahr", "–" if is_nan(change_pct(252)) else Money.signed_pct(change_pct(252), 1)],
	]
