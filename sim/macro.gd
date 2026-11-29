class_name Macro
extends RefCounted
## Makroökonomie: Konjunkturzyklus (Regime-Wechsel), Outputlücke, Inflation,
## Leitzins (Taylor-Regel), Arbeitslosigkeit (Okun), Löhne und Rohstoffpreise.
## Wird monatlich fortgeschrieben; die Zentralbank tagt alle 6 Wochen.

enum Regime { AUFSCHWUNG, BOOM, ABSCHWUNG, REZESSION }

const REGIME_NAMES: Array[String] = ["Aufschwung", "Boom", "Abschwung", "Rezession"]
const REGIME_GAP_TARGET: Array[float] = [0.5, 2.0, -0.5, -3.0]
## Übergangswahrscheinlichkeiten pro Monat: TRANSITIONS[von] = {nach: p}
const TRANSITIONS := [
	{1: 0.03, 2: 0.012},
	{2: 0.06},
	{3: 0.05, 0: 0.04},
	{0: 0.08},
]

var r_star := 0.5
var pi_target := 2.0
var rate_step := 0.25
var rate_floor := 0.0
var trend_growth := 1.3
var nairu := 5.5
var productivity_growth := 1.0

var regime: int = Regime.AUFSCHWUNG
var regime_months := 0
var output_gap := 0.0  ## Prozent
var inflation := 2.0  ## Prozent p. a.
var policy_rate := 2.5  ## Prozent p. a.
var unemployment := 5.5  ## Prozent
var cpi := 1.0
var wage_index := 1.0
var productivity_index := 1.0
var real_trend := 1.0
var months := 0
var recessions := 0

## id -> {"name", "vol", "cyc", "jump", "pass", "x", "index"}
var commodities: Dictionary = {}

var hist_gap := PackedFloat32Array()
var hist_inflation := PackedFloat32Array()
var hist_rate := PackedFloat32Array()
var hist_unemployment := PackedFloat32Array()
var hist_cpi := PackedFloat64Array()
var hist_regime := PackedInt32Array()


func setup(country: Country, commodity_defs: Array) -> void:
	r_star = country.r_star
	pi_target = country.inflation_target
	rate_step = country.rate_step
	rate_floor = country.rate_floor
	policy_rate = country.start_rate
	trend_growth = country.trend_growth
	nairu = country.nairu
	productivity_growth = country.productivity_growth
	inflation = country.start_inflation
	unemployment = country.start_unemployment
	for cd in commodity_defs:
		var d: Dictionary = cd
		commodities[d["id"]] = {
			"name": d["name"], "vol": float(d["vol"]), "cyc": float(d["cyc"]),
			"jump": float(d["jump"]), "pass": float(d["inflation_pass"]),
			"x": 0.0, "index": 1.0, "contract": 1.0,
		}
	_record()


func regime_name() -> String:
	return REGIME_NAMES[regime]


func real_gdp() -> float:
	return real_trend * (1.0 + output_gap / 100.0)


## Kassapreis-Index eines Rohstoffs
func commodity_index(id: String) -> float:
	if not commodities.has(id):
		return cpi
	var d: Dictionary = commodities[id]
	return d["index"]


## Vertragspreis (gleitender Durchschnitt, ~5 Monate Absicherung)
func commodity_contract_index(id: String) -> float:
	if not commodities.has(id):
		return cpi
	var d: Dictionary = commodities[id]
	return d["contract"]


## Schreibt die Wirtschaft um einen Monat fort. Gibt Ereignisse zurück.
func update_month(rng: SimRng) -> Dictionary:
	var events := {}
	months += 1
	regime_months += 1

	# Konjunkturregime
	var trans: Dictionary = TRANSITIONS[regime]
	var roll := rng.uniform()
	var acc := 0.0
	for k in trans.keys():
		acc += float(trans[k])
		if roll < acc:
			var old := regime
			regime = int(k)
			regime_months = 0
			events["regime_changed"] = true
			events["old_regime"] = old
			if regime == Regime.REZESSION:
				recessions += 1
			break

	# Outputlücke folgt dem Regime-Ziel mit Trägheit und Rauschen
	output_gap += 0.15 * (REGIME_GAP_TARGET[regime] - output_gap) + rng.normal(0.0, 0.15)
	output_gap = clampf(output_gap, -8.0, 5.0)

	# Rohstoffe: log-Abweichung vom Preisniveau, mean-reverting, konjunkturabhängig, Sprünge
	var pass_through := 0.0
	for id in commodities.keys():
		var cd: Dictionary = commodities[id]
		var x: float = cd["x"]
		var target := 0.03 * output_gap * float(cd["cyc"])
		var nx := x + 0.05 * (target - x) + rng.normal(0.0, float(cd["vol"]) / sqrt(12.0))
		if rng.chance(float(cd["jump"])):
			nx += rng.normal(0.0, 0.25)
		nx = clampf(nx, -1.2, 1.5)
		pass_through += (nx - x) * float(cd["pass"])
		cd["x"] = nx

	# Inflation: verankert am Ziel, Phillips-Kurve, Rohstoff-Durchwirkung
	inflation += 0.06 * (pi_target + 0.35 * output_gap - inflation) + rng.normal(0.0, 0.10) + pass_through
	inflation = clampf(inflation, -2.0, 15.0)

	# Arbeitsmarkt (Okun)
	unemployment += 0.1 * ((nairu - 0.5 * output_gap) - unemployment)

	# Indizes
	var wage_growth := inflation + productivity_growth - 0.4 * (unemployment - nairu)
	wage_index *= 1.0 + wage_growth / 1200.0
	productivity_index *= 1.0 + productivity_growth / 1200.0
	cpi *= 1.0 + inflation / 1200.0
	real_trend *= 1.0 + trend_growth / 1200.0
	for id in commodities.keys():
		var cd2: Dictionary = commodities[id]
		cd2["index"] = cpi * exp(float(cd2["x"]))
		cd2["contract"] = float(cd2["contract"]) * 0.8 + float(cd2["index"]) * 0.2

	_record()
	return events


## Zinsentscheid nach Taylor-Regel, geglättet in 0,25-Schritten. Gibt die Änderung zurück.
func central_bank_meeting() -> float:
	var target := maxf(rate_floor, r_star + inflation + 0.5 * (inflation - pi_target) + 0.5 * output_gap)
	var move := snappedf(clampf((target - policy_rate) * 0.5, -0.5, 0.5), rate_step)
	var new_rate := maxf(rate_floor, policy_rate + move)
	move = new_rate - policy_rate
	policy_rate = new_rate
	return move


func _record() -> void:
	hist_gap.append(output_gap)
	hist_inflation.append(inflation)
	hist_rate.append(policy_rate)
	hist_unemployment.append(unemployment)
	hist_cpi.append(cpi)
	hist_regime.append(regime)
