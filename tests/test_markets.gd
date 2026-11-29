extends SceneTree
## Tests für M3: ETFs, Anleihen, Rohstoffe, Krypto, Optionsscheine, Kapitalmaßnahmen,
## Wertpapierkredit und Leerverkauf.
## Aufruf: godot --headless --path <projekt> -s res://tests/test_markets.gd

var _fail: Array[String] = []
var _passed := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_fail.append(msg)


func _init() -> void:
	_test_setup()
	_test_etf_tracking()
	_test_bonds()
	_test_etf_distribution_tax()
	_test_crypto_weekend_and_tax()
	_test_gold_holding_period()
	_test_warrants()
	_test_margin_and_call()
	_test_short()
	_test_split()
	_test_hack()
	_test_replay()
	print("")
	print("Markttests: %d bestanden, %d fehlgeschlagen" % [_passed, _fail.size()])
	for f in _fail:
		print("FEHLER: " + f)
	quit(0 if _fail.is_empty() else 1)


func _world(seed_value: int = 5) -> GameWorld:
	var w := GameWorld.new()
	w.setup(seed_value)
	w.add_player("Test")
	return w


func _to_trading_day(w: GameWorld) -> void:
	w.step_day()
	while not w.calendar.is_trading_day():
		w.step_day()


func _test_setup() -> void:
	var w := _world()
	var m := w.markets
	_check(m.etfs.size() == 6, "ETF-Anzahl falsch")
	_check(m.bonds.size() == 10, "Anleihen-Anzahl falsch: %d" % m.bonds.size())
	_check(m.commodities.size() == 4, "Rohstoff-Anzahl falsch")
	_check(m.coins.size() == 6, "Coin-Anzahl falsch")
	_check(m.warrants.size() == 60, "Optionsschein-Anzahl falsch: %d" % m.warrants.size())
	for b in m.bonds:
		_check(absf(b.clean_price(w.calendar.day_index) - 100.0) < 3.0, "Neue Anleihe %s nicht bei ca. 100 %%: %.2f" % [b.ticker, b.clean_price(w.calendar.day_index)])
	var y2 := m.gov_yield(2.0, w.macro)
	var y30 := m.gov_yield(30.0, w.macro)
	print("Zinskurve: 2 J. %.2f %%, 10 J. %.2f %%, 30 J. %.2f %%" % [y2, m.gov_yield(10.0, w.macro), y30])
	_check(y30 > y2, "Zinskurve nicht normal (30 J. ≤ 2 J.)")
	for wr in m.warrants:
		_check(wr.price > 0.0, "Optionsschein ohne Preis")
	_check(w.instrument("NRC") != null and w.instrument("NLXETF") != null and w.instrument("MKF") != null, "Instrumentsuche fehlerhaft")
	w.dispose()


func _test_etf_tracking() -> void:
	var w := _world(8)
	var etf: EtfInstrument = w.instrument("NLXETF")
	var idx0 := w.exchange.index_level
	var dist := 0.0
	for i in 2:
		w.run_year()
	for d in etf.distributions:
		dist += float(d["amount"])
	# Der Aktienkorb des ETFs folgt dem Kursindex abzüglich der laufenden Kosten (0,1 % p. a.)
	var basket_ret := etf.basket / 100.0
	var idx_ret := w.exchange.index_level / idx0
	print("2 Jahre: NLX-Kursindex %+.2f %%, ETF-Korb %+.2f %%, Ausschüttungen %s € je Anteil (%d×)" % [(idx_ret - 1) * 100, (basket_ret - 1) * 100, Money.num(dist), etf.distributions.size()])
	_check(absf(basket_ret / idx_ret / pow(1.0 - 0.001 / 252.0, 504) - 1.0) < 0.002, "ETF-Korb weicht vom Index ab")
	_check(etf.distributions.size() >= 2 and dist > 3.0, "Zu wenige ETF-Ausschüttungen: %d" % etf.distributions.size())
	w.dispose()


func _test_bonds() -> void:
	var w := _world(4)
	var p := w.player
	p.giro = Money.c(5000.0)
	p.freistellung = Money.c(1000.0)
	_to_trading_day(w)
	var b2: BondInstrument = null
	for b in w.markets.bonds:
		if b.issuer == null and b.maturity_day - b.issue_day < 800:
			b2 = b
	var r := w.act("order", {"ticker": b2.ticker, "side": "buy", "shares": 10, "kind": "market"})
	_check(r["ok"], "Anleihekauf: " + str(r["msg"]))
	for i in 400:
		w.step_day()
	_check(p.interest_year > 0 or p.transactions.any(func(t: Dictionary) -> bool: return t["kind"] == "kupon"), "Kein Kupon erhalten")
	for i in 400:
		w.step_day()
	_check(p.shares_held(b2.ticker) == 0, "2-jährige Anleihe nach Fälligkeit noch im Depot")
	_check(not b2.listed, "Fällige Anleihe noch notiert")
	var reissued := false
	for b in w.markets.bonds:
		if b.listed and b.issuer == null and b.issue_day > b2.issue_day and b.maturity_day - b.issue_day < 800:
			reissued = true
	_check(reissued, "Keine neue 2-jährige Staatsanleihe nach Fälligkeit")
	var ok := p.transactions.any(func(t: Dictionary) -> bool: return t["kind"] == "rueckzahlung")
	_check(ok, "Keine Rückzahlung verbucht")
	w.dispose()


func _test_etf_distribution_tax() -> void:
	var w := _world(6)
	var p := w.player
	p.giro = Money.c(10000.0)
	_to_trading_day(w)
	w.act("order", {"ticker": "NLXETF", "side": "buy", "shares": 50, "kind": "market"})
	var found := {}
	for i in 200:
		w.step_day()
		for t in p.transactions:
			if t["kind"] == "ausschuettung":
				found = t
		if not found.is_empty():
			break
	_check(not found.is_empty(), "Keine ETF-Ausschüttung erhalten")
	if not found.is_empty():
		var gross := Money.c(float(found["price"]) * int(found["shares"]))
		var expect := roundi(roundi(gross * 0.7) * 0.26375)
		_check(absi(int(found["tax"]) - expect) <= 1, "Teilfreistellung falsch: Steuer %d statt %d" % [int(found["tax"]), expect])
	w.dispose()


func _test_crypto_weekend_and_tax() -> void:
	var w := _world(12)
	var p := w.player
	p.giro = Money.c(5000.0)
	while w.calendar.weekday != 6:
		w.step_day()
	var r := w.act("order", {"ticker": "LMA", "side": "buy", "shares": 20, "kind": "market"})
	_check(r["ok"] and p.shares_held("LMA") == 20, "Krypto am Samstag nicht handelbar: " + str(r["msg"]))
	var fee_ok: bool = int(p.transactions[-1]["fee"]) >= 100
	_check(fee_ok, "Kryptogebühr fehlt")
	# Kurzfristiger Gewinn → privates Veräußerungsgeschäft
	var coin: CryptoCoin = w.instrument("LMA")
	w.run_days(30)
	coin.price *= 3.0
	r = w.act("order", {"ticker": "LMA", "side": "sell", "shares": 20, "kind": "market"})
	_check(r["ok"], "Kryptoverkauf: " + str(r["msg"]))
	_check(p.private_gains_year > Money.c(1000.0), "Privater Veräußerungsgewinn nicht erfasst: %d" % p.private_gains_year)
	_check(p.tax_year == 0, "Krypto fälschlich mit Abgeltungssteuer belegt")
	var tax_before := p.tax_total
	var gains := p.private_gains_year
	while w.calendar.month != 1 or w.calendar.day != 2:
		w.step_day()
	var itax := p.tax_total - tax_before
	print("Krypto-Gewinn %s → Einkommensteuer %s (%s)" % [Money.fmt(gains), Money.fmt(itax), Money.pct(float(itax) / float(gains) * 100.0, 1)])
	_check(itax > 0 and float(itax) / float(gains) < 0.45, "Einkommensteuer auf Kryptogewinn unplausibel")
	_check(p.private_gains_year == 0, "Private Gewinne nicht abgerechnet")
	w.dispose()


func _test_gold_holding_period() -> void:
	var w := _world(13)
	var p := w.player
	p.giro = Money.c(5000.0)
	_to_trading_day(w)
	w.act("order", {"ticker": "GOLD", "side": "buy", "shares": 30, "kind": "market"})
	w.run_days(380)
	_to_trading_day(w)
	var g: CommodityEtc = w.instrument("GOLD")
	g.price *= 1.5
	var before := p.private_gains_year
	var r := w.act("order", {"ticker": "GOLD", "side": "sell", "shares": 30, "kind": "market"})
	_check(r["ok"], "Goldverkauf: " + str(r["msg"]))
	_check(p.private_gains_year == before and p.transactions[-1]["tax"] == 0, "Gold nach über 1 Jahr nicht steuerfrei")
	w.dispose()


func _test_warrants() -> void:
	var w := _world(14)
	var p := w.player
	p.giro = Money.c(3000.0)
	_to_trading_day(w)
	var wr: WarrantInstrument = null
	for x in w.markets.warrants:
		if x.underlying == StockExchange.INDEX_NAME and x.is_call and absf(x.strike / x.spot - 1.0) < 0.05 and wr == null:
			wr = x
	print("ATM-Call %s: Preis %s €, Hebel %.1f" % [wr.display_name, Money.num(wr.price, 3), wr.leverage()])
	_check(wr.leverage() > 3.0, "Hebel eines ATM-Calls unplausibel")
	var n := int(500.0 / wr.price)
	var r := w.act("order", {"ticker": wr.ticker, "side": "buy", "shares": n, "kind": "market"})
	_check(r["ok"], "Optionsscheinkauf: " + str(r["msg"]))
	while wr.listed:
		w.step_day()
	_check(p.shares_held(wr.ticker) == 0, "Optionsschein nach Fälligkeit noch im Depot")
	var ok := p.transactions.any(func(t: Dictionary) -> bool: return t["kind"] == "faelligkeit")
	_check(ok, "Fälligkeit nicht abgerechnet")
	print("Fälligkeit: Basiswert %s, Auszahlung je Schein %s €" % [Money.num(wr.spot, 0), Money.num(wr.final_price, 3)])
	w.dispose()


func _biggest_stock(w: GameWorld) -> Stock:
	var best: Stock = null
	for s in w.exchange.listed_stocks():
		if best == null or s.market_cap() > best.market_cap():
			best = s
	return best


func _test_margin_and_call() -> void:
	var w := _world(15)
	var p := w.player
	p.giro = Money.c(12000.0)
	_to_trading_day(w)
	var s := _biggest_stock(w)
	var r := w.act("margin", {"on": true})
	_check(not r["ok"], "Wertpapierkredit ohne Depot freigeschaltet")
	var n := int(10000.0 / s.price)
	w.act("order", {"ticker": s.ticker, "side": "buy", "shares": n, "kind": "market"})
	r = w.act("margin", {"on": true})
	_check(r["ok"], "Wertpapierkredit: " + str(r["msg"]))
	var cap := p.margin_capacity(w)
	var extra := int(Money.eur(cap) * 0.9 / (s.price * (1.0 - s.collateral_rate)))
	r = w.act("order", {"ticker": s.ticker, "side": "buy", "shares": extra, "kind": "market"})
	_check(r["ok"] and p.margin_debt > 0, "Kauf auf Kredit fehlgeschlagen: " + str(r["msg"]))
	print("Kauf auf Kredit: Schulden %s, freie Sicherheiten %s" % [Money.fmt(p.margin_debt), Money.fmt(p.margin_capacity(w))])
	var too_much := w.act("order", {"ticker": s.ticker, "side": "buy", "shares": extra * 10, "kind": "market"})
	_check(not too_much["ok"], "Überzogener Kreditkauf wurde zugelassen")
	# Kurssturz → Nachschuss → Zwangsglattstellung
	s.price *= 0.4
	s.prev_close = s.price
	s.fv *= 0.4
	var liquidated := false
	for i in 10:
		_to_trading_day(w)
		if p.transactions.any(func(t: Dictionary) -> bool: return str(t["note"]) == "Zwangsglattstellung"):
			liquidated = true
			break
	_check(liquidated, "Keine Zwangsglattstellung nach Kurssturz")
	_check(p.margin_capacity(w) >= 0 or (p.positions.is_empty() and p.margin_debt == 0), "Nach Glattstellung weiter unterdeckt")
	w.dispose()


func _test_short() -> void:
	var w := _world(16)
	var p := w.player
	p.giro = Money.c(30000.0)
	_to_trading_day(w)
	var s := _biggest_stock(w)
	var r := w.act("order", {"ticker": s.ticker, "side": "sell", "shares": 10, "kind": "market"})
	_check(not r["ok"], "Leerverkauf ohne Wertpapierkredit möglich")
	w.act("order", {"ticker": "NLXETF", "side": "buy", "shares": 60, "kind": "market"})
	r = w.act("margin", {"on": true})
	_check(r["ok"], "Margin für Leerverkauf: " + str(r["msg"]))
	var n := int(5000.0 / s.price)
	r = w.act("order", {"ticker": s.ticker, "side": "sell", "shares": n, "kind": "market"})
	_check(r["ok"] and p.shorts.has(s.ticker), "Leerverkauf fehlgeschlagen: " + str(r["msg"]))
	var nw0 := p.net_worth(w)
	s.price *= 0.8
	var nw1 := p.net_worth(w)
	_check(nw1 > nw0, "Kursrückgang erhöht Nettovermögen beim Leerverkauf nicht")
	r = w.act("order", {"ticker": s.ticker, "side": "buy", "shares": n, "kind": "market"})
	_check(r["ok"] and not p.shorts.has(s.ticker), "Eindeckung fehlgeschlagen: " + str(r["msg"]))
	var cov: Dictionary = p.transactions[-1]
	print("Leerverkauf %d %s, Kurs −20 %%: Ergebnis nach Steuern %s" % [n, s.ticker, Money.fmt(int(cov["amount"]))])
	_check(int(cov["amount"]) > 0, "Leerverkauf mit Kursrückgang ohne Gewinn")
	w.dispose()


func _test_split() -> void:
	var w := _world(17)
	var p := w.player
	p.giro = Money.c(5000.0)
	_to_trading_day(w)
	var s := _biggest_stock(w)
	w.act("order", {"ticker": s.ticker, "side": "buy", "shares": 10, "kind": "market"})
	var basis := p.cost_basis(s.ticker)
	s.price = 2000.0
	s.prev_close = 2000.0
	s.fv = 2000.0
	_to_trading_day(w)
	_check(p.shares_held(s.ticker) == 100 and p.cost_basis(s.ticker) == basis, "Split nicht korrekt übernommen: %d Stück" % p.shares_held(s.ticker))
	_check(s.price < 500.0, "Kurs nach Split nicht angepasst")
	w.dispose()


func _test_hack() -> void:
	var w := _world(18)
	var p := w.player
	p.giro = Money.c(5000.0)
	w.act("order", {"ticker": "HFM", "side": "buy", "shares": 50, "kind": "market"})
	p.on_instrument_event(w, {"type": "hack", "ticker": ""})
	_check(p.shares_held("HFM") == 0, "Coins nach Hack noch vorhanden")
	w.act("order", {"ticker": "HFM", "side": "buy", "shares": 50, "kind": "market"})
	w.act("crypto_wallet", {"on": true})
	p.on_instrument_event(w, {"type": "hack", "ticker": ""})
	_check(p.shares_held("HFM") == 50, "Coins in eigener Wallet gestohlen")
	w.dispose()


func _test_replay() -> void:
	var w := _world(19)
	var p := w.player
	w.act("freistellung", {"amount": 1000.0})
	w.run_days(15)
	w.act("order", {"ticker": "NRC", "side": "buy", "shares": 1, "kind": "market"})
	_to_trading_day(w)
	w.act("order", {"ticker": "NLXETF", "side": "buy", "shares": 1, "kind": "market"})
	w.run_days(200)
	w.act("crypto_wallet", {"on": true})
	w.run_days(120)
	var r := SaveGame.save(w, "_test_m3")
	_check(r["ok"], "Speichern M3")
	var w2 := SaveGame.load_slot("_test_m3")
	_check(w2 != null and w2.player.net_worth(w2) == p.net_worth(w), "Laden mit neuen Anlageklassen weicht ab")
	if w2 != null:
		_check(w2.instrument("NRC").price == w.instrument("NRC").price, "Kryptokurs nach Laden abweichend")
		w2.dispose()
	DirAccess.remove_absolute(SaveGame.SAVE_DIR + "/_test_m3.json")
	w.dispose()
