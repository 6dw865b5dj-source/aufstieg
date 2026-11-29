extends SceneTree
## Headless-Tests der Spielerlogik (Ebene 1).
## Aufruf: godot --headless --path <projekt> -s res://tests/test_player.gd

var _fail: Array[String] = []
var _passed := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_fail.append(msg)


func _init() -> void:
	_test_salary()
	_test_annuity()
	_test_month_cashflow()
	_test_trading_and_tax()
	_test_limit_orders()
	_test_loans()
	_test_insolvency()
	_test_save_replay()
	_test_long_passive()
	print("")
	print("Spielertests: %d bestanden, %d fehlgeschlagen" % [_passed, _fail.size()])
	for f in _fail:
		print("FEHLER: " + f)
	quit(0 if _fail.is_empty() else 1)


func _world(seed_value: int = 5) -> GameWorld:
	var w := GameWorld.new()
	w.setup(seed_value)
	w.add_player("Test")
	return w


func _test_salary() -> void:
	var c := Country.new()
	c.from_dict(GameWorld._load("res://data/country_neuland.json"))
	var s := c.net_salary(2400.0)
	print("Netto bei 2.400 € brutto: %.2f € (SV %.2f, Steuer %.2f)" % [s["net"], s["social"], s["tax"]])
	_check(float(s["net"]) > 1650.0 and float(s["net"]) < 1800.0, "Nettogehalt 2.400 € unplausibel: %.2f" % s["net"])
	_check(c.income_tax_year(12000.0) == 0.0, "Grundfreibetrag nicht steuerfrei")
	_check(absf(c.income_tax_year(100000.0) - (0.42 * 100000 - 10911.92)) < 1.0, "Einkommensteuer Zone 4 falsch")
	_check(absf(c.capital_tax_rate() - 0.26375) < 1e-9, "Abgeltungssteuersatz falsch")


func _test_annuity() -> void:
	var r := Player.annuity(Money.c(1000.0), 9.9, 24)
	print("Rate 1.000 € / 9,9 %% / 24 Monate: %s" % Money.fmt(r))
	_check(r > 4580 and r < 4640, "Annuität unplausibel: %d" % r)


func _test_month_cashflow() -> void:
	var w := _world()
	var p := w.player
	_check(p.giro == Money.c(1000.0), "Startguthaben nicht 1.000 €")
	_check(p.loans.size() == 1, "Startkredit fehlt")
	var net := p.net_income_month(w)
	var fc := p.fixed_costs(w)
	var rate := p.loan_payments()
	w.run_days(32)  # über das Monatsende
	var lm := p.last_month
	print("Erster Monat: Einkommen %s, Fixkosten %s, Kredit %s, Ereignisse %s → Giro %s" % [
		Money.fmt(int(lm["income"])), Money.fmt(int(lm["fixed"])), Money.fmt(int(lm["loans"])),
		Money.fmt(int(lm["events"])), Money.fmt(p.giro)])
	var expect := Money.c(1000.0) + net - fc - rate + int(lm["events"]) + int(lm["interest"])
	_check(absi(p.giro - expect) <= 2, "Monatsabrechnung stimmt nicht: %d statt %d" % [p.giro, expect])
	w.dispose()


func _cheapest(w: GameWorld) -> Stock:
	var best: Stock = null
	for s in w.exchange.listed_stocks():
		if best == null or s.price < best.price:
			best = s
	return best


func _test_trading_and_tax() -> void:
	var w := _world()
	var p := w.player
	while not w.calendar.is_trading_day():
		w.step_day()
	var r := w.act("freistellung", {"amount": 1000.0})
	_check(r["ok"], "Freistellungsauftrag: " + str(r["msg"]))
	var s := _cheapest(w)
	var n := int(800.0 / s.price)
	var giro0 := p.giro
	r = w.act("order", {"ticker": s.ticker, "side": "buy", "shares": n, "kind": "market"})
	_check(r["ok"], "Kauf fehlgeschlagen: " + str(r["msg"]))
	_check(p.shares_held(s.ticker) == n, "Stückzahl im Depot falsch")
	_check(giro0 - p.giro == p.cost_basis(s.ticker), "Einstand ≠ Abbuchung")
	print("Kauf %d %s: Einstand %s (Gebühr %s)" % [n, s.ticker, Money.fmt(p.cost_basis(s.ticker)), Money.fmt(p.fees_total)])
	r = w.act("order", {"ticker": s.ticker, "side": "sell", "shares": n + 1, "kind": "market"})
	_check(not r["ok"], "Leerverkauf hätte abgelehnt werden müssen")
	r = w.act("order", {"ticker": s.ticker, "side": "buy", "shares": 100000, "kind": "market"})
	_check(not r["ok"], "Kauf ohne Deckung hätte abgelehnt werden müssen")

	# Steuerlogik direkt prüfen
	var t := p._tax_on_gain(w, Money.c(600.0))
	_check(t == 0 and p.allowance_used == Money.c(600.0), "Gewinn im Freibetrag wurde besteuert")
	t = p._tax_on_gain(w, Money.c(1400.0))
	_check(t == roundi(Money.c(1000.0) * 0.26375), "Steuer über Freibetrag falsch: %d" % t)
	p._tax_on_gain(w, -Money.c(500.0))
	_check(p.pot_stocks == Money.c(500.0), "Aktienverlusttopf falsch")
	t = p._tax_on_income(w, Money.c(300.0))
	_check(t == roundi(Money.c(300.0) * 0.26375), "Dividende: Aktienverlust darf nicht verrechnet werden")
	t = p._tax_on_gain(w, Money.c(300.0))
	_check(t == 0 and p.pot_stocks == Money.c(200.0), "Aktiengewinn nicht mit Aktienverlust verrechnet")

	# Verkauf
	w.run_days(30)
	while not w.calendar.is_trading_day():
		w.step_day()
	var before := p.giro
	r = w.act("order", {"ticker": s.ticker, "side": "sell", "shares": n, "kind": "market"})
	_check(r["ok"], "Verkauf fehlgeschlagen: " + str(r.get("msg", "")))
	_check(p.shares_held(s.ticker) == 0 and not p.positions.has(s.ticker), "Position nach Verkauf nicht leer")
	_check(p.giro > before, "Verkaufserlös nicht gutgeschrieben")
	w.dispose()


func _test_limit_orders() -> void:
	var w := _world(9)
	var p := w.player
	while not w.calendar.is_trading_day():
		w.step_day()
	var s := _cheapest(w)
	var lim := snappedf(s.price * 0.97, 0.01)
	var r := w.act("order", {"ticker": s.ticker, "side": "buy", "shares": 5, "kind": "limit", "limit": lim, "validity": "gtc"})
	_check(r["ok"] and p.orders.size() == 1, "Limitorder nicht angelegt: " + str(r["msg"]))
	var hit := false
	for i in 400:
		w.step_day()
		if p.shares_held(s.ticker) > 0:
			hit = true
			break
	_check(hit and p.orders.is_empty(), "Kauflimit wurde in 400 Tagen nicht ausgeführt")
	if hit:
		var lot: Dictionary = p.positions[s.ticker][0]
		var px := (float(int(lot["cost"])) - p.order_fee(lim * 5)) / 100.0 / 5.0
		_check(px <= lim + 0.01, "Limit überschritten: %.2f > %.2f" % [px, lim])
	# Tagesorder verfällt
	while not w.calendar.is_trading_day():
		w.step_day()
	r = w.act("order", {"ticker": s.ticker, "side": "buy", "shares": 1, "kind": "limit", "limit": snappedf(s.price * 0.5, 0.01), "validity": "tag"})
	w.run_days(5)
	_check(p.orders.is_empty(), "Tagesorder ist nicht verfallen")
	# Stop-Loss
	var stop := snappedf(s.price * 0.9, 0.01)
	r = w.act("order", {"ticker": s.ticker, "side": "sell", "shares": p.shares_held(s.ticker), "kind": "stop", "limit": stop, "validity": "gtc"})
	_check(r["ok"] or p.shares_held(s.ticker) == 0, "Stop-Loss nicht angelegt: " + str(r["msg"]))
	w.dispose()


func _test_loans() -> void:
	var w := _world()
	var p := w.player
	var off := p.loan_offer(w, Money.c(5000.0), 48)
	print("Kreditangebot 5.000 € / 48 Monate: %s" % off["msg"])
	_check(off.has("rate") and float(off["rate"]) > 3.0, "Kreditzins unplausibel")
	var big := p.loan_offer(w, Money.c(70000.0), 12)
	_check(not big["ok"], "Unbezahlbarer Kredit wurde genehmigt")
	var r := w.act("loan", {"amount": 2000.0, "months": 36})
	_check(r["ok"] and p.loans.size() == 2, "Kredit nicht ausgezahlt: " + str(r["msg"]))
	var id := int(p.loans[1]["id"])
	r = w.act("repay", {"id": id, "amount": 500.0})
	_check(r["ok"], "Sondertilgung: " + str(r["msg"]))
	_check(int(p.loans[1]["balance"]) == Money.c(1500.0), "Restschuld nach Sondertilgung falsch")
	w.dispose()


func _test_insolvency() -> void:
	var w := _world()
	var p := w.player
	p.fixed_base = 6000.0  # Lebensstil weit über dem Einkommen
	var months := 0
	while not p.insolvent and months < 12:
		w.run_days(31)
		months += 1
	print("Privatinsolvenz nach %d Monaten (Bonität %.0f)" % [months, p.score])
	_check(p.insolvent, "Keine Privatinsolvenz trotz dauerhafter Überschuldung")
	_check(not w.act("tagesgeld", {"amount": 1.0})["ok"], "Aktionen nach Insolvenz möglich")
	w.dispose()


func _test_save_replay() -> void:
	var w := _world(11)
	var p := w.player
	w.act("freistellung", {"amount": 801.0})
	w.run_days(10)
	while not w.calendar.is_trading_day():
		w.step_day()
	var s := _cheapest(w)
	w.act("order", {"ticker": s.ticker, "side": "buy", "shares": int(500.0 / s.price), "kind": "market"})
	w.run_days(200)
	w.act("tagesgeld", {"amount": 100.0})
	w.run_days(100)
	var res := SaveGame.save(w, "_test")
	_check(res["ok"], "Speichern: " + str(res["msg"]))
	var w2 := SaveGame.load_slot("_test")
	_check(w2 != null, "Laden fehlgeschlagen")
	if w2 != null:
		_check(w2.calendar.day_index == w.calendar.day_index, "Datum nach Laden falsch")
		_check(w2.player.net_worth(w2) == p.net_worth(w), "Nettovermögen nach Laden abweichend: %d vs %d" % [w2.player.net_worth(w2), p.net_worth(w)])
		_check(w2.exchange.tr_level == w.exchange.tr_level, "Börse nach Laden abweichend")
		_check(w2.player.freistellung == Money.c(801.0), "Freistellungsauftrag nach Laden fehlt")
		w2.dispose()
	DirAccess.remove_absolute(SaveGame.SAVE_DIR + "/_test.json")
	w.dispose()


func _test_long_passive() -> void:
	var w := _world(3)
	var p := w.player
	for i in 10:
		w.run_year()
	print("10 Jahre passiv: Alter %d, Giro %s, Nettovermögen %s, Bonität %.0f, Job %s, Kredite %d" % [
		p.age(w), Money.fmt(p.giro), Money.fmt(p.net_worth(w)), p.score, "ja" if p.employed else "nein", p.loans.size()])
	_check(p.loans.is_empty(), "Startkredit nach 10 Jahren nicht getilgt")
	_check(p.networth_hist.size() >= 119, "Vermögensverlauf fehlt")
	w.dispose()
