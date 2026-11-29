class_name WarrantInstrument
extends Instrument
## Optionsschein (Call oder Put) einer Emissionsbank auf den NLX oder eine Aktie.
## Bewertung nach Black-Scholes mit impliziter Volatilität; bei Fälligkeit
## Barausgleich des inneren Werts, sonst Totalverlust.

var underlying := ""  ## "NLX" oder Ticker einer Aktie
var is_call := true
var strike := 100.0
var expiry_day := 0
var ratio := 0.1  ## Bezugsverhältnis
var iv := 0.25
var spot := 100.0
var delta := 0.0


func _init() -> void:
	kind = "optionsschein"
	tax_class = TaxClass.TERMIN
	collateral_rate = 0.0
	unit_label = "Optionsschein"


func half_spread() -> float:
	return clampf(0.005 / maxf(price, 0.001), 0.002, 0.25)


func daily_vol() -> float:
	return 0.04


func adv() -> float:
	return 1e6


func apply_impact(_units: int, _is_buy: bool) -> void:
	pass  # Emittent stellt Kurse auf Basis des Modells


func intrinsic(s: float) -> float:
	return maxf(0.0, (s - strike) if is_call else (strike - s)) * ratio


func reprice(s: float, day: int, r: float, q: float, sigma: float) -> void:
	spot = s
	iv = sigma
	var t := (expiry_day - day) / 365.0
	if t <= 0.0:
		price = maxf(intrinsic(s), 0.001)
		delta = 0.0
		return
	var st := sigma * sqrt(t)
	var d1 := (log(s / strike) + (r - q + 0.5 * sigma * sigma) * t) / st
	var d2 := d1 - st
	var v := 0.0
	if is_call:
		v = s * exp(-q * t) * _ncdf(d1) - strike * exp(-r * t) * _ncdf(d2)
		delta = exp(-q * t) * _ncdf(d1)
	else:
		v = strike * exp(-r * t) * _ncdf(-d2) - s * exp(-q * t) * _ncdf(-d1)
		delta = -exp(-q * t) * _ncdf(-d1)
	price = maxf(v * ratio, 0.001)


## Hebel (Omega): prozentuale Änderung des Scheins je 1 % Bewegung des Basiswerts
func leverage() -> float:
	return absf(delta) * spot * ratio / maxf(price, 0.001)


## Standardnormalverteilung (Abramowitz/Stegun 7.1.26)
static func _ncdf(x: float) -> float:
	var t := 1.0 / (1.0 + 0.2316419 * absf(x))
	var d := 0.3989423 * exp(-x * x / 2.0)
	var p := d * t * (0.3193815 + t * (-0.3565638 + t * (1.781478 + t * (-1.821256 + t * 1.330274))))
	return 1.0 - p if x > 0.0 else p


func info(w: GameWorld) -> Array:
	var days_left := expiry_day - w.calendar.day_index
	return [
		["Typ", "Call (setzt auf steigende Kurse)" if is_call else "Put (setzt auf fallende Kurse)"],
		["Basiswert", underlying + "  (aktuell %s)" % Money.num(spot, 2)],
		["Basispreis", Money.num(strike, 2)],
		["Bezugsverhältnis", Money.num(ratio, 2)],
		["Fälligkeit", "%s (noch %d Tage)" % [SimCalendar.date_str(expiry_day), maxi(days_left, 0)]],
		["Innerer Wert", Money.num(intrinsic(spot), 3) + " €"],
		["Hebel (Omega)", Money.num(leverage(), 1)],
		["Implizite Volatilität", Money.pct(iv * 100.0, 1)],
		["Steuer", "Termingeschäft (allgemeiner Topf)"],
		["Risiko", "Totalverlust möglich, wenn der Schein wertlos verfällt"],
	]
