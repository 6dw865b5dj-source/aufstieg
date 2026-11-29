class_name StockExchange
extends RefCounted
## Börse mit agentenbasierter Kursbildung:
##   Δ ln P = κ·ln(Ziel/P) + β·Marktfaktor + Einzelrauschen + Momentum
##   Ziel   = fairer Wert · exp(β·Marktstimmung + Firmenstimmung)
## Dazu Quartalszahlen mit Überraschungseffekt, Dividenden-Abschläge,
## Panikphasen bei Überbewertung, Geld-Brief-Spanne und Markteinfluss großer Orders.

const INDEX_NAME := "NLX"
const KAPPA := 0.014  ## Rückkehr zum fairen Wert je Handelstag (Fundamentalisten)
const MARKET_VOL := 0.15  ## Marktfaktor p. a.
const MOMENTUM := 0.05  ## Trendfolger
const MOOD_RHO := 0.995
const MOOD_SD := 0.05  ## stationäre Streuung der Marktstimmung (log)
const SENT_RHO := 0.99
const SENT_SD := 0.008  ## tägliche Firmenstimmung
const PANIC_BASE := 0.00015
const PANIC_BUBBLE := 0.002
const BUBBLE_LEVEL := 1.25
const TURNOVER := 0.004  ## Tagesumsatz als Anteil der Marktkapitalisierung
const IMPACT_Y := 0.8  ## Wurzelgesetz des Markteinflusses
const SPLIT_LEVEL := 500.0

var country: Country
var stocks: Array[Stock] = []
var by_ticker: Dictionary = {}
var g_industry: Dictionary = {}  ## Branchen-ID -> langfristiges Nominalwachstum

var mood := 0.0
var vol_mult := 1.0
var index_level := 1000.0
var tr_level := 1000.0
var index_hist := PackedFloat64Array()
var tr_hist := PackedFloat64Array()
var day_hist := PackedInt32Array()
var panics := 0
var events: Array[Dictionary] = []  ## Ereignisse des letzten Handelstags
var ratios: Dictionary = {}  ## Branchen-ID ("" = alle) -> [Kursfaktor, Dividendenanteil] des letzten Tages
var last_m := 0.0  ## Marktfaktor des letzten Handelstags
var last_mood_change := 0.0


func setup(p_country: Country, industries: Array[Industry]) -> void:
	country = p_country
	for ind in industries:
		g_industry[ind.id] = (country.trend_growth * ind.income_elast + country.inflation_target) / 100.0 * 0.9


func g_for(s: Stock) -> float:
	return g_industry[s.company.industry.id]


func listed_stocks() -> Array[Stock]:
	var out: Array[Stock] = []
	for s in stocks:
		if s.listed:
			out.append(s)
	return out


## Börsengang: Aktienzahl so wählen, dass der Kurs etwa beim Zielpreis liegt.
func list_company(c: Company, macro: Macro, day: int, rng: SimRng, ipo_discount: float,
		target_price: float) -> Stock:
	var s := Stock.new()
	s.company = c
	s.ticker = c.ticker
	s.display_name = c.name
	s.ipo_day = day
	s.beta = c.industry.beta * rng.range_f(0.85, 1.15)
	s.book_equity = Money.eur(c.equity())
	s.debt_eur = Money.eur(c.debt)
	s.e_smooth = c.estimate_annual_net_income(macro, country)
	c.shares_outstanding = 1
	s.update_fv(macro, g_for(s))
	c.shares_outstanding = maxi(100000, roundi(s.fv / target_price))
	s.update_fv(macro, g_for(s))
	s.price = s.fv * (1.0 - ipo_discount)
	s.prev_close = s.price
	var size_factor := clampf(pow(5e9 / maxf(s.market_cap(), 1e6), 0.12), 0.6, 2.5)
	s.idio_daily = c.industry.idio_vol * size_factor / sqrt(252.0)
	s.collateral_rate = 0.6 if s.market_cap() > 5e9 else 0.4
	s.update_analysts(rng)
	stocks.append(s)
	by_ticker[s.ticker] = s
	return s


func delist(c: Company, day: int) -> void:
	var s: Stock = by_ticker.get(c.ticker)
	if s == null or not s.listed:
		return
	s.delisting = true
	s.final_price = maxf(0.01, s.price * 0.03)
	s.delist_day = day


func valuation_ratio() -> float:
	var cap := 0.0
	var fair := 0.0
	for s in stocks:
		if s.listed:
			cap += s.market_cap()
			fair += s.fv * s.shares()
	return cap / maxf(fair, 1.0)


func on_rate_change(delta: float) -> void:
	mood -= delta * 0.04


func on_regime_change(new_regime: int) -> void:
	if new_regime == Macro.Regime.REZESSION:
		mood -= 0.06
	elif new_regime == Macro.Regime.AUFSCHWUNG:
		mood += 0.03


func on_report(c: Company, report: Dictionary, macro: Macro, rng: SimRng) -> void:
	var s: Stock = by_ticker.get(c.ticker)
	if s == null or not s.listed:
		return
	report["published"] = true
	var g := g_for(s)
	var cons := s.consensus_eps(g, rng)
	var fv_old := s.fv
	s.ingest_report(report, g)
	s.update_fv(macro, g)
	var eps: float = report["eps"]
	var denom := maxf(absf(cons), maxf(absf(eps) * 0.5, 0.01))
	var surprise := clampf((eps - cons) / denom, -1.0, 1.0)
	var jump := clampf(0.06 * surprise + 0.4 * log(s.fv / fv_old), -0.15, 0.15)
	s.price = maxf(0.01, s.price * exp(jump))
	s.sentiment += 0.04 * surprise
	s.last_surprise = surprise
	s.update_analysts(rng)
	s.collateral_rate = 0.6 if s.market_cap() > 5e9 else 0.4


## Negative Firmennachricht: sofortiger Abschlag und gedrückte Stimmung
func on_company_shock(c: Company, severity: float, rng: SimRng) -> void:
	var s: Stock = by_ticker.get(c.ticker)
	if s == null or not s.listed:
		return
	s.price = maxf(0.01, s.price * exp(-severity * rng.range_f(0.05, 0.12)))
	s.sentiment -= 0.05 * severity


func on_ex_dividend(c: Company, dps: float, day: int) -> void:
	var s: Stock = by_ticker.get(c.ticker)
	if s == null or not s.listed or dps <= 0.0:
		return
	s.div_today += dps
	s.dividends.append({"day": day, "dps": dps})


func step_day(macro: Macro, rng: SimRng, day: int) -> void:
	events.clear()
	var m := rng.normal(0.0, MARKET_VOL / sqrt(252.0) * vol_mult)
	var p := PANIC_BASE
	if valuation_ratio() > BUBBLE_LEVEL:
		p += PANIC_BUBBLE
	var mood_before := mood
	if rng.chance(p):
		mood -= rng.range_f(0.12, 0.22)
		m += rng.normal(-0.04, 0.015)
		vol_mult = 2.5
		panics += 1
		events.append({"type": "panic"})
	mood = mood * MOOD_RHO + rng.normal(0.0, MOOD_SD * sqrt(1.0 - MOOD_RHO * MOOD_RHO))
	vol_mult = 1.0 + (vol_mult - 1.0) * 0.95
	last_m = m
	last_mood_change = mood - mood_before

	# Verkettung je Branche und gesamt: [Vortag, heute, Dividenden]
	var chain := {"": [0.0, 0.0, 0.0]}
	for s in stocks:
		if not s.listed:
			continue
		var n := float(s.shares())
		var iid := s.company.industry.id
		if not chain.has(iid):
			chain[iid] = [0.0, 0.0, 0.0]
		# Verkettung über den Vortagesschluss: Kurssprünge zwischen zwei Handelstagen
		# (Quartalszahlen, große Orders) zählen so zur Indexentwicklung.
		var prev := s.prev_close * n
		var d := 0.0
		if s.delisting:
			s.price = s.final_price
			s.listed = false
			s.delisting = false
		else:
			if s.div_today > 0.0:
				var dv := minf(s.div_today, s.price * 0.5)
				s.price -= dv
				d = dv * n
				s.div_today = 0.0
			s.update_fv(macro, g_for(s))
			s.sentiment = s.sentiment * SENT_RHO + rng.normal(0.0, SENT_SD)
			var target := log(s.fv) + mood * s.beta + s.sentiment
			var lp := log(s.price)
			var dl := KAPPA * (target - lp) + s.beta * m 					+ rng.normal(0.0, s.idio_daily * vol_mult) + MOMENTUM * s.momentum()
			s.price = maxf(0.01, s.price * exp(dl))
		var now := s.price * n
		for key in ["", iid]:
			var c: Array = chain[key]
			c[0] = float(c[0]) + prev
			c[1] = float(c[1]) + now
			c[2] = float(c[2]) + d
		s.push_close(day)
		# Aktiensplit bei sehr hohem Kurs (Optik, Handelbarkeit für Privatanleger)
		if s.listed and s.price > SPLIT_LEVEL:
			var ratio := 10 if s.price > SPLIT_LEVEL * 3.0 else 5
			s.split(ratio)
			s.company.shares_outstanding *= ratio
			events.append({"type": "split", "ticker": s.ticker, "ratio": ratio})
	ratios.clear()
	for key in chain.keys():
		var c: Array = chain[key]
		if float(c[0]) > 0.0:
			ratios[key] = [float(c[1]) / float(c[0]), float(c[2]) / float(c[0])]
	if ratios.has(""):
		var r: Array = ratios[""]
		index_level *= float(r[0])
		tr_level *= float(r[0]) + float(r[1])
	index_hist.append(index_level)
	tr_hist.append(tr_level)
	day_hist.append(day)


# ---------------------------------------------------------------- Handel

func quote(ticker: String) -> Dictionary:
	var s: Stock = by_ticker.get(ticker)
	if s == null:
		return {}
	return s.quote()


## Schätzt Ausführungskurs und Kurseinfluss einer Marktorder.
func estimate_fill(ticker: String, shares: int, is_buy: bool) -> Dictionary:
	var s: Stock = by_ticker.get(ticker)
	if s == null or not s.listed:
		return {}
	return s.estimate_fill(shares, is_buy)


## Führt eine Marktorder aus; die Hälfte des Einflusses bleibt dauerhaft im Kurs.
func execute_order(ticker: String, shares: int, is_buy: bool) -> Dictionary:
	var s: Stock = by_ticker.get(ticker)
	if s == null or not s.listed:
		return {}
	var est := s.estimate_fill(shares, is_buy)
	s.apply_impact(shares, is_buy)
	return est
