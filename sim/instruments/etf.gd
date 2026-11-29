class_name EtfInstrument
extends Instrument
## Ausschüttender Index-ETF. Bildet den NLX ("") oder eine Branche nach,
## sammelt Dividenden der enthaltenen Aktien und schüttet sie vierteljährlich aus.
## Steuer: Aktienfonds mit 30 % Teilfreistellung.

var industry_id := ""
var index_name := ""
var ter := 0.002
var basket := 100.0  ## Wert der Aktien je Anteil
var cash := 0.0  ## aufgelaufene, noch nicht ausgeschüttete Dividenden je Anteil
var distributions: Array[Dictionary] = []  ## {"day", "amount"}


func _init() -> void:
	kind = "etf"
	tax_class = TaxClass.FONDS
	shortable = true
	collateral_rate = 0.7
	unit_label = "Anteil"


func half_spread() -> float:
	return 0.0005 if industry_id == "" else 0.0015


func daily_vol() -> float:
	return 0.01


func adv() -> float:
	return 5e7 if industry_id == "" else 1e7


## ETFs werden per Arbitrage am inneren Wert gehalten: kein bleibender Kurseinfluss
func apply_impact(_units: int, _is_buy: bool) -> void:
	pass


func step(ratios: Dictionary) -> void:
	if ratios.has(industry_id):
		var r: Array = ratios[industry_id]
		cash += basket * float(r[1])
		basket *= float(r[0])
	basket *= 1.0 - ter / 252.0
	price = basket + cash


func distribute(day: int) -> float:
	var d := floorf(cash * 100.0) / 100.0
	cash -= d
	price = basket + cash
	if d > 0.0:
		distributions.append({"day": day, "amount": d})
	return d


func info(w: GameWorld) -> Array:
	var dist12 := 0.0
	for d in distributions:
		if int(d["day"]) > w.calendar.day_index - 366:
			dist12 += float(d["amount"])
	return [
		["Abbildung", index_name],
		["Laufende Kosten (TER)", Money.pct(ter * 100.0)],
		["Ausschüttung", "vierteljährlich"],
		["Ausschüttungsrendite (12 M.)", Money.pct(dist12 / price * 100.0, 1) if dist12 > 0.0 else "–"],
		["Aufgelaufene Erträge", Money.num(cash) + " € je Anteil"],
		["Steuer", "Aktienfonds: 30 % Teilfreistellung"],
		["Beleihungswert", Money.pct(collateral_rate * 100.0, 0)],
		["Volatilität (60 T.)", Money.pct(recent_vol(60) * 100.0, 1)],
	]
