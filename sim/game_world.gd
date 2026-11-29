class_name GameWorld
extends RefCounted
## Die Spielwelt: verbindet Kalender, Makro, Branchen, Unternehmen und Börse.
## Reine Simulationslogik ohne Nodes – läuft headless und im Spiel identisch.

signal news_posted(item: Dictionary)

const MAX_NEWS := 500
const SHOCK_RATE := 0.004  ## Rückschläge je Firma und Monat bei mittlerem Management (~5 % p. a.)

var rng: SimRng
var country: Country
var calendar: SimCalendar
var macro: Macro
var exchange: StockExchange
var markets: Markets
var real_estate: RealEstateMarket
var strategies: Dictionary = {}
var industries: Array[Industry] = []
var industry_by_id: Dictionary = {}
var companies: Array[Company] = []
var month_index := 0
var next_cb_day := 0
var scheduled: Array[Dictionary] = []
var news: Array[Dictionary] = []
var used_tickers: Dictionary = {}
var _next_company_id := 1
var world_seed := 0
var player: Player
var action_log: Array[Dictionary] = []  ## Spieleraktionen für Speichern per Wiederholung
var replaying := false
var test_start := false  ## Testmodus: Startkapital für Immobilien-/Depottests

# Statistik
var insolvencies := 0
var ipos := 0
var max_balance_error := 0


func setup(seed_value: int, data_dir: String = "res://data") -> void:
	world_seed = seed_value
	rng = SimRng.new(seed_value)
	country = Country.new()
	country.from_dict(_load(data_dir + "/country_neuland.json"))
	calendar = SimCalendar.new()
	calendar.setup(country.start_year, country.holidays_fixed, country.holidays_easter_offsets)
	macro = Macro.new()
	var cdefs: Dictionary = _load(data_dir + "/commodities.json")
	macro.setup(country, cdefs["commodities"])
	var sdefs: Dictionary = _load(data_dir + "/strategies.json")
	strategies = sdefs["strategies"]

	var idefs: Dictionary = _load(data_dir + "/industries.json")
	for d in idefs["industries"]:
		var ind := Industry.new()
		ind.from_dict(d)
		industries.append(ind)
		industry_by_id[ind.id] = ind

	exchange = StockExchange.new()
	exchange.setup(country, industries)

	var compdefs: Dictionary = _load(data_dir + "/companies.json")
	var shares_by_ind: Dictionary = {}
	for d in compdefs["companies"]:
		var cd: Dictionary = d
		var ind: Industry = industry_by_id[cd["industry"]]
		var strat_id: String = cd["strategy"]
		var strat: Dictionary = strategies[strat_id]
		var c := _new_company(cd["name"], cd["ticker"])
		c.setup(ind, strat_id, strat, float(cd["mgmt"]), float(cd["share"]),
				ind.base_units_year, ind.base_price, float(strat["leverage"]), macro, 0)
		ind.companies.append(c)
		if not shares_by_ind.has(ind.id):
			shares_by_ind[ind.id] = [] as Array[float]
		var arr: Array[float] = shares_by_ind[ind.id]
		arr.append(float(cd["share"]))
	for ind in industries:
		var arr: Array[float] = shares_by_ind.get(ind.id, [] as Array[float])
		ind.calibrate_reach(arr)
	for c in companies:
		exchange.list_company(c, macro, calendar.day_index, rng, 0.0, rng.range_f(15.0, 120.0))
	next_cb_day = calendar.day_index + country.meeting_interval_days
	# Dividenden für das Geschäftsjahr vor Spielbeginn (Hauptversammlungen April bis Juni)
	for c in companies:
		var est := c.estimate_annual_net_income(macro, country)
		if est > 0.0:
			var dps := floorf(est * float(c.strat["payout"]) / c.shares_outstanding * 100.0) / 100.0
			if dps > 0.0:
				scheduled.append({"day": calendar.day_index + rng.range_i(100, 170), "type": "dividend",
						"company": c, "dps": dps, "buyback": 0})
	markets = Markets.new()
	markets.setup(self)
	real_estate = RealEstateMarket.new()
	real_estate.setup(self)


## Sucht ein handelbares Wertpapier (Aktie oder anderes Instrument) über den Ticker.
func instrument(ticker: String) -> Instrument:
	var s: Instrument = exchange.by_ticker.get(ticker)
	if s != null:
		return s
	return markets.by_ticker.get(ticker)


static func _load(path: String) -> Dictionary:
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Datendatei fehlerhaft: " + path)
		return {}
	return parsed


func _new_company(p_name: String, p_ticker: String) -> Company:
	var c := Company.new()
	c.id = _next_company_id
	_next_company_id += 1
	c.name = p_name
	c.ticker = p_ticker
	used_tickers[p_ticker] = true
	companies.append(c)
	return c


## Legt die Spielfigur an (Ebene 1: Privatperson mit Startkredit).
func add_player(p_name: String, data_dir: String = "res://data", p_test_start: bool = false) -> void:
	player = Player.new()
	player.setup(self, _load(data_dir + "/player_start.json"), p_name, world_seed)
	test_start = p_test_start
	if test_start:
		# Testmodus: Kapital und Einkommen, um Immobilien sofort ausprobieren zu können
		player.giro += Money.c(200000.0)
		player.gross_base = 5500.0
		player.score = 92.0
		post_news("spieler", "TESTMODUS: 200.000 € Startkapital, 5.500 € brutto im Monat, Bonität 92.")
	post_news("spieler", "Willkommen, %s! Die Bank hat dir %s ausgezahlt. Tipp: Erteile unter \"Bank\" einen Freistellungsauftrag, damit Gewinne bis 1.000 € steuerfrei bleiben." % [
			p_name, Money.fmt(player.giro)])


## Führt eine Spieleraktion aus und protokolliert sie (für Speichern/Laden).
func act(type: String, p: Dictionary) -> Dictionary:
	if player == null:
		return {"ok": false, "msg": "Kein Spieler."}
	var res := player.handle_action(self, type, p)
	if res.get("ok", false) and not replaying:
		action_log.append({"day": calendar.day_index, "type": type, "p": p})
	return res


## Löst die gegenseitigen Referenzen (Firma <-> Branche <-> Aktie), damit der Speicher frei wird.
func dispose() -> void:
	for ind in industries:
		ind.companies.clear()
	for s in exchange.stocks:
		s.company = null
	for c in companies:
		c.industry = null
	scheduled.clear()
	companies.clear()
	industries.clear()
	exchange.stocks.clear()
	exchange.by_ticker.clear()
	if markets != null:
		markets.dispose()
	if real_estate != null:
		real_estate.dispose()


func active_companies() -> Array[Company]:
	var out: Array[Company] = []
	for c in companies:
		if c.active:
			out.append(c)
	return out


func post_news(kind: String, text: String, data: Dictionary = {}) -> void:
	var item := {"day": calendar.day_index, "date": calendar.date_de(), "kind": kind, "text": text}
	item.merge(data)
	news.append(item)
	if news.size() > MAX_NEWS:
		news.remove_at(0)
	news_posted.emit(item)


# ---------------------------------------------------------------- Zeitablauf

func step_day() -> void:
	var prev_month := calendar.month
	var prev_year := calendar.year
	calendar.advance()
	if calendar.month != prev_month:
		_month_end(prev_year, prev_month)
	var trading := calendar.is_trading_day()
	if trading:
		if calendar.day_index >= next_cb_day:
			_central_bank_meeting()
			next_cb_day += country.meeting_interval_days
		_process_scheduled()
		exchange.step_day(macro, rng, calendar.day_index)
		for ev in exchange.events:
			match str(ev["type"]):
				"panic":
					post_news("markt", "Panik an der Börse: Der %s bricht ein." % StockExchange.INDEX_NAME)
				"split":
					var st: Stock = exchange.by_ticker.get(ev["ticker"])
					post_news("firma", "Aktiensplit bei %s im Verhältnis 1:%d." % [st.title(), int(ev["ratio"])],
							{"ticker": ev["ticker"]})
					if player != null:
						player.on_split(self, str(ev["ticker"]), int(ev["ratio"]))
		markets.step_trading(self)
	markets.step_crypto(self, trading)
	for ev in markets.events:
		if ev.has("text"):
			post_news("markt" if str(ev["type"]) != "news" else "anlage", str(ev["text"]), {"ticker": ev.get("ticker", "")})
		if player != null:
			player.on_instrument_event(self, ev)
	markets.events.clear()
	if player != null:
		player.process_orders(self, trading)


func run_days(n: int) -> void:
	for i in n:
		step_day()


func run_year() -> void:
	var target := calendar.year + 1
	while calendar.year < target:
		step_day()


func _central_bank_meeting() -> void:
	var delta := macro.central_bank_meeting()
	if absf(delta) > 1e-9:
		exchange.on_rate_change(delta)
		var verb := "erhöht" if delta > 0.0 else "senkt"
		post_news("zins", "%s %s den Leitzins auf %s." % [country.cb_name, verb, Money.pct(macro.policy_rate)],
				{"delta": delta})


func _month_end(year: int, month: int) -> void:
	# 1. Produktion, Absatz und Monatsabschluss
	for ind in industries:
		ind.update_aggregates()
	for ind in industries:
		for c in ind.companies:
			c.plan_production(macro, month)
		ind.allocate_month(macro, month)
	var climate := clampf(1.0 + 0.08 * macro.output_gap, 0.7, 1.15)
	var failed: Array[Company] = []
	for ind in industries:
		for c in ind.companies:
			c.credit_climate = climate
			if c.close_month(macro, month_index, month):
				if not _try_rescue_capital(c):
					failed.append(c)
			elif rng.chance(SHOCK_RATE * (1.6 - c.mgmt)):
				var kind: String = rng.pick(Company.SHOCK_KINDS)
				var sev := c.apply_shock(kind)
				exchange.on_company_shock(c, sev, rng)
				post_news("firma", "%s %s." % [c.name, Company.shock_text(kind)],
						{"ticker": c.ticker, "shock": kind})

	# 2. Quartals- und Jahresabschluss
	if month % 3 == 0:
		for ind in industries:
			for c in ind.companies:
				if failed.has(c):
					continue
				var rep := c.close_quarter(country, year, month / 3)
				CompanyAI.decide_quarter(c, ind, macro, rng, month_index)
				var annual := {}
				var delay := rng.range_i(20, 45)
				if month == 12:
					annual = c.close_year(year)
					delay = rng.range_i(55, 85)
				scheduled.append({"day": calendar.day_index + delay, "type": "report",
						"company": c, "report": rep, "annual": annual})

	for c in failed:
		_insolvency(c)

	real_estate.update_month(self)
	for ev2 in real_estate.events:
		post_news("immobilien", str(ev2["text"]))
	real_estate.events.clear()

	if player != null:
		player.month_end(self)
		if month == 12:
			player.year_end(self)

	for c in companies:
		if c.active:
			max_balance_error = maxi(max_balance_error, absi(c.balance_error()))

	# 3. Makro für den neuen Monat fortschreiben
	var ev := macro.update_month(rng)
	if ev.has("regime_changed"):
		exchange.on_regime_change(macro.regime)
		post_news("konjunktur", "Konjunktur: Die Wirtschaft geht in die Phase \"%s\" über." % macro.regime_name())

	_check_entrants()
	month_index += 1


func _process_scheduled() -> void:
	var today := calendar.day_index
	var keep: Array[Dictionary] = []
	var due: Array[Dictionary] = []
	for ev in scheduled:
		if int(ev["day"]) > today:
			keep.append(ev)
		else:
			due.append(ev)
	scheduled = keep
	for ev in due:
		var c: Company = ev["company"]
		if not c.active:
			continue
		match str(ev["type"]):
			"report":
				var rep: Dictionary = ev["report"]
				exchange.on_report(c, rep, macro, rng)
				var annual: Dictionary = ev["annual"]
				if not annual.is_empty():
					var dps: float = annual["dps"]
					var bb: int = annual.get("buyback", 0)
					if dps > 0.0 or bb > 0:
						scheduled.append({"day": today + rng.range_i(30, 50), "type": "dividend",
								"company": c, "dps": dps, "buyback": bb})
			"dividend":
				var paid := 0.0
				if float(ev["dps"]) > 0.0:
					paid = c.pay_dividend(float(ev["dps"]))
					exchange.on_ex_dividend(c, paid, today)
					if player != null and paid > 0.0:
						player.on_dividend(self, c.ticker, paid)
				var bb: int = ev.get("buyback", 0)
				var st: Stock = exchange.by_ticker.get(c.ticker)
				if bb > 0 and st != null and st.listed:
					var before := c.shares_outstanding
					var n := c.buy_back(bb, st.price)
					if n > 0:
						st.price *= 1.0 + 0.3 * float(n) / float(before)
						post_news("firma", "%s kauft %s eigene Aktien zurück (%s)." % [c.name, Money.num(float(n), 0),
								Money.fmt_big(n * st.price)], {"ticker": c.ticker})


## Rettung durch Kapitalerhöhung: Aktionäre zeichnen neue Aktien mit Abschlag.
## Gelingt nur, wenn der Kapitalbedarf im Verhältnis zum Börsenwert tragbar ist.
func _try_rescue_capital(c: Company) -> bool:
	var st: Stock = exchange.by_ticker.get(c.ticker)
	if st == null or not st.listed:
		return false
	var need := Money.eur(-c.cash + 3 * c.min_cash())
	var mcap := st.market_cap()
	if need <= 0.0 or need > mcap * 0.5 or c.equity() <= 0:
		return false
	if not rng.chance(0.3 + 0.4 * c.mgmt):
		return false
	var p_old := st.price
	var issue := p_old * 0.75
	var n := ceili(need / issue)
	var old_n := c.shares_outstanding
	c.capital_increase(n, issue)
	var terp := (p_old * old_n + issue * n) / float(old_n + n)
	st.price = terp
	st.fv = st.fv * old_n / float(old_n + n) + issue * n / float(old_n + n)
	post_news("firma", "Kapitalerhöhung bei %s: %s neue Aktien zu %s € (Bezugsrechte für Altaktionäre)." % [
			c.name, Money.num(float(n), 0), Money.num(issue)], {"ticker": c.ticker})
	if player != null:
		player.on_rights(self, c.ticker, p_old - terp)
	return true


func _insolvency(c: Company) -> void:
	c.active = false
	c.insolvency_month = month_index
	c.industry.companies.erase(c)
	exchange.delist(c, calendar.day_index)
	insolvencies += 1
	post_news("insolvenz", "%s (%s) hat Insolvenz angemeldet." % [c.name, c.ticker], {"ticker": c.ticker})


func _check_entrants() -> void:
	for ind in industries:
		var n := ind.companies.size()
		var p := 0.0
		if n < 4:
			p = 1.0 / 6.0
		elif n < 5:
			p = 1.0 / 12.0
		elif n < 7 and ind.margin_last_year() > ind.base_margin() * 1.4:
			p = 1.0 / 36.0
		if p > 0.0 and rng.chance(p):
			_found_company(ind)


func _found_company(ind: Industry) -> void:
	var pool: Array = []
	for e in ind.entrant_pool:
		var pair: Array = e
		if not used_tickers.has(pair[1]):
			pool.append(pair)
	if pool.is_empty():
		return
	var pick: Array = rng.pick(pool)
	var strat_ids := strategies.keys()
	var strat_id: String = rng.pick(strat_ids)
	var strat: Dictionary = strategies[strat_id]
	var c := _new_company(pick[0], pick[1])
	var units_year := ind.last_demand_units * 12.0
	c.setup(ind, strat_id, strat, rng.range_f(0.4, 0.8), 0.04, units_year, ind.avg_price, 0.0,
			macro, month_index)
	c.last_demand_month = calendar.month - 1 if calendar.month > 1 else 12
	c.last_demand_units = units_year * 0.04 / 12.0
	ind.companies.append(c)
	ind.calibrate_entrant(c, 0.04)
	exchange.list_company(c, macro, calendar.day_index, rng, 0.1, rng.range_f(10.0, 40.0))
	ipos += 1
	post_news("ipo", "Börsengang: %s (%s) startet in der Branche %s." % [c.name, c.ticker, ind.name],
			{"ticker": c.ticker})
