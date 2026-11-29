class_name Stock
extends RefCounted
## Eine börsennotierte Aktie. Der faire Wert basiert ausschließlich auf
## veröffentlichten Quartalsberichten (kein Insiderwissen des Marktes).

var company: Company
var ticker := ""
var price := 1.0
var prev_close := 1.0
var fv := 1.0  ## fairer Wert je Aktie
var e_smooth := 0.0  ## geglätteter Jahresgewinn in Euro
var e_long := 0.0  ## Durchschnittsgewinn der letzten 3 Jahre (annualisiert)
var book_equity := 0.0  ## Euro, aus dem letzten Bericht
var debt_eur := 0.0
var firm_g := 0.0
var sentiment := 0.0
var beta := 1.0
var idio_daily := 0.015
var listed := true
var delisting := false
var final_price := 0.0
var ipo_day := 0
var delist_day := -1
var div_today := 0.0
var last_surprise := 0.0
var published: Array[Dictionary] = []
var dividends: Array[Dictionary] = []  ## {"day", "dps"}
var closes := PackedFloat32Array()
var _ret_window: Array[float] = []


func shares() -> int:
	return company.shares_outstanding


func market_cap() -> float:
	return price * shares()


## Diskontsatz (Anteil p. a.) aus langfristigem Zins, Beta und Verschuldung.
## Der lange Zins reagiert nur teilweise auf den Leitzins (Erwartung der Normalisierung).
func discount_rate(macro: Macro) -> float:
	var lev_prem := 4.0
	if book_equity > 0.0:
		lev_prem = clampf((debt_eur / book_equity - 1.0) * 1.0, 0.0, 4.0)
	var long_rate := 0.3 * macro.policy_rate + 0.7 * (macro.r_star + macro.pi_target) + 1.0
	return (long_rate + 5.8 * beta + lev_prem) / 100.0


## Normalisierter Gewinn: Analysten schauen durch den Konjunkturzyklus
func normalized_earnings() -> float:
	return 0.6 * e_smooth + 0.4 * e_long


func update_fv(macro: Macro, g_industry: float) -> void:
	var r := discount_rate(macro)
	var g := clampf(g_industry + firm_g, -0.01, r - 0.03)
	var eq := 0.0
	var e := normalized_earnings()
	if e > 0.0:
		eq = e * (1.0 + g) / (r - g)
	eq = maxf(eq, 0.5 * book_equity)
	fv = maxf(eq / float(shares()), 0.05)


## Analystenkonsens für das nächste Quartal (EPS)
func consensus_eps(g_industry: float, rng: SimRng) -> float:
	var n := published.size()
	var base := e_smooth / 4.0 / float(shares())
	if n >= 5:
		var same_q_ly: float = published[n - 4]["eps"]
		var last: float = published[n - 1]["eps"]
		var last_ly: float = published[n - 5]["eps"]
		var yoy := 0.0
		if absf(last_ly) > 1e-6:
			yoy = clampf(last / last_ly - 1.0, -0.5, 0.5)
		if same_q_ly > 0.0:
			base = same_q_ly * (1.0 + 0.5 * yoy + 0.5 * g_industry)
		else:
			base = same_q_ly + absf(same_q_ly) * 0.5 * yoy
	elif n >= 4:
		var sq: float = published[n - 4]["eps"]
		base = sq * (1.0 + g_industry)
	return base * (1.0 + rng.normal(0.0, 0.04))


## Bericht in die Bewertungsgrundlagen übernehmen
func ingest_report(report: Dictionary, g_industry: float) -> void:
	published.append(report)
	var n := published.size()
	var k := mini(4, n)
	var ttm := 0.0
	for i in range(n - k, n):
		ttm += Money.eur(int(published[i]["net_income"]))
	ttm *= 4.0 / k
	e_smooth = 0.8 * e_smooth + 0.2 * ttm
	# Dreijahresschnitt (12 Quartale) für die konjunkturbereinigte Bewertung
	var k12 := mini(12, n)
	var long_sum := 0.0
	for i in range(n - k12, n):
		long_sum += Money.eur(int(published[i]["net_income"]))
	e_long = long_sum * 4.0 / k12
	if n < 12:
		e_long = (e_long * n + e_smooth * (12 - n)) / 12.0
	book_equity = Money.eur(int(report["equity"]))
	debt_eur = Money.eur(int(report["debt"]))
	if n >= 5:
		var rev_now := float(int(report["revenue"]))
		var rev_ly := float(int(published[n - 5]["revenue"]))
		if rev_ly > 0.0:
			firm_g = clampf(0.1 * ((rev_now / rev_ly - 1.0) - g_industry), -0.01, 0.01)


func push_close() -> void:
	var r := 0.0
	if prev_close > 0.0:
		r = log(price / prev_close)
	_ret_window.append(r)
	if _ret_window.size() > 20:
		_ret_window.remove_at(0)
	closes.append(price)
	prev_close = price


func momentum() -> float:
	if _ret_window.is_empty():
		return 0.0
	var s := 0.0
	for r in _ret_window:
		s += r
	return s / _ret_window.size()


## Annualisierte Volatilität über die gesamte Historie
func realized_vol() -> float:
	var n := closes.size()
	if n < 30:
		return 0.0
	var s := 0.0
	var s2 := 0.0
	for i in range(1, n):
		var r := log(float(closes[i]) / float(closes[i - 1]))
		s += r
		s2 += r * r
	var cnt := float(n - 1)
	var mean := s / cnt
	return sqrt(maxf(s2 / cnt - mean * mean, 0.0) * 252.0)
