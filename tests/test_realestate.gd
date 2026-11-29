extends SceneTree
## Headless-Tests Immobilien (M3b): Markt, Kauf, Finanzierung, Vermietung, Steuern, Verkauf.
## Aufruf: godot --headless --path <projekt> -s res://tests/test_realestate.gd [-- --market-only]

var _fail: Array[String] = []
var _passed := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_fail.append(msg)


func _init() -> void:
	var market_only := OS.get_cmdline_user_args().has("--market-only")
	_test_market_long(market_only)
	if not market_only:
		_test_bank_rejects_beginner()
		_test_purchase_and_costs()
		_test_rent_and_tax()
		_test_self_use()
		_test_rent_increase()
		_test_sale_tax()
		_test_refinance()
		_test_foreclosure()
		_test_save_replay()
		_test_save_load_test_start()
	print("")
	print("Immobilientests: %d bestanden, %d fehlgeschlagen" % [_passed, _fail.size()])
	for f in _fail:
		print("FEHLER: " + f)
	quit(0 if _fail.is_empty() else 1)


func _world(seed_value: int = 5) -> GameWorld:
	var w := GameWorld.new()
	w.setup(seed_value)
	w.add_player("Test")
	return w


# ================================================================ Markt

func _test_market_long(market_full: bool) -> void:
	var growth_all: Array[float] = []
	var dd_all: Array[float] = []
	var vol_all: Array[float] = []
	var rent_growth: Array[float] = []
	var corr_all: Array[float] = []
	for sd in ([1, 2, 3, 4, 5, 6] if market_full else [1, 2]):
		var w := GameWorld.new()
		w.setup(sd)
		var m := w.real_estate
		var r10 := PackedFloat64Array([m.r10(w)])
		for y in 40:
			for mo in 12:
				w.run_days(1)
				while w.calendar.day != 1:
					w.step_day()
			r10.append(m.r10(w))
		var line := "Seed %d:" % sd
		for id in m.city_ids:
			var c := m.city(id)
			var ph: PackedFloat64Array = c["price_hist"]
			var rh: PackedFloat64Array = c["rent_hist"]
			var n := ph.size()
			var g := pow(ph[n - 1] / ph[0], 12.0 / (n - 1)) - 1.0
			var rg := pow(rh[n - 1] / rh[0], 12.0 / (n - 1)) - 1.0
			growth_all.append(g * 100.0)
			rent_growth.append(rg * 100.0)
			var peak := ph[0]
			var dd := 0.0
			var rets := PackedFloat64Array()
			for i in range(12, n, 12):
				rets.append(log(ph[i] / ph[i - 12]))
			for v in ph:
				peak = maxf(peak, v)
				dd = minf(dd, v / peak - 1.0)
			dd_all.append(dd * 100.0)
			vol_all.append(_sd(rets) * 100.0)
			# Zinsänderung (3 J.) gegen Preisänderung (3 J.)
			var xs := PackedFloat64Array()
			var ys := PackedFloat64Array()
			for yy in range(3, 40, 3):
				xs.append(r10[yy] - r10[yy - 3])
				ys.append(log(ph[yy * 12] / ph[(yy - 3) * 12]))
			corr_all.append(_corr(xs, ys))
			line += "  %s %+.1f%%/J (Miete %+.1f%%, DD %.0f%%, Rendite %.1f%%)" % [c["name"], g * 100.0, rg * 100.0, dd * 100.0,
					float(c["market_rent"]) * 12.0 / float(c["price"]) * 100.0]
		print(line)
		_check(m.listings.size() >= 8, "Zu wenige Angebote: %d" % m.listings.size())
		w.dispose()
	var mg := _mean(growth_all)
	print("Mittel: Preise %+.2f %%/J, Mieten %+.2f %%/J, Schwankung %.1f %% p. a., max. Rückgang Ø %.0f %% (schlimmster %.0f %%), Korrelation Zins/Preis %.2f" % [
			mg, _mean(rent_growth), _mean(vol_all), _mean(dd_all), dd_all.min(), _mean(corr_all)])
	_check(mg > 1.5 and mg < 4.5, "Preisentwicklung unplausibel: %.2f %%" % mg)
	_check(_mean(vol_all) > 1.5 and _mean(vol_all) < 8.0, "Preisschwankung unplausibel")
	_check(_mean(dd_all) < -4.0 and dd_all.min() > -45.0, "Rückgänge unplausibel")
	_check(_mean(corr_all) < -0.2, "Preise reagieren nicht auf Zinsen")


static func _mean(a: Array[float]) -> float:
	var s := 0.0
	for v in a:
		s += v
	return s / maxf(1.0, a.size())


static func _sd(a: PackedFloat64Array) -> float:
	var m := 0.0
	for v in a:
		m += v
	m /= a.size()
	var s := 0.0
	for v in a:
		s += (v - m) * (v - m)
	return sqrt(s / maxf(1.0, a.size() - 1))


static func _corr(x: PackedFloat64Array, y: PackedFloat64Array) -> float:
	var n := x.size()
	var mx := 0.0
	var my := 0.0
	for i in n:
		mx += x[i]
		my += y[i]
	mx /= n
	my /= n
	var sxy := 0.0
	var sxx := 0.0
	var syy := 0.0
	for i in n:
		sxy += (x[i] - mx) * (y[i] - my)
		sxx += (x[i] - mx) * (x[i] - mx)
		syy += (y[i] - my) * (y[i] - my)
	return sxy / maxf(sqrt(sxx * syy), 1e-12)


# ================================================================ Spieler

## Gutverdienender Spieler mit Eigenkapital (Testabkürzung, keine Aktion)
func _rich(w: GameWorld) -> Player:
	var p := w.player
	p.giro = Money.c(400000.0)
	p.gross_base = 6000.0
	p.score = 92.0
	return p


## Präpariert ein Angebot: Typ Wohnung, vermietet oder leer
func _flat(w: GameWorld, rented: bool) -> Property:
	var m := w.real_estate
	var l: Property = null
	for x in m.listings:
		if x.type == "wohnung":
			l = x
			break
	if l == null:
		l = m.listings[0]
		l.type = "wohnung"
		l.units = 1
	l.size = 70.0
	l.year_built = 1995
	l.condition = 0.6
	l.occupied = 1 if rented else 0
	l.arrears.clear()
	l.rent_m2 = snappedf(m.mietspiegel_m2(l), 0.01) if rented else 0.0
	l.ask = m.value_of(l)
	l.reserve = l.ask
	l.listed_until = w.calendar.day_index + 400
	return l


func _buy(w: GameWorld, l: Property, equity_share: float, bind: int = 10) -> Dictionary:
	var nk := w.real_estate.purchase_costs(l, l.ask)
	var eq := int(nk["total"]) + roundi(l.ask * equity_share)
	return w.act("re_buy", {"id": l.id, "price": Money.eur(l.ask), "equity": Money.eur(eq), "bind": bind, "tilgung": 2.0})


func _test_bank_rejects_beginner() -> void:
	var w := _world()
	var p := w.player
	var best: Property = null
	for l in w.real_estate.listings:
		if best == null or l.ask < best.ask:
			best = l
	var off := p.re.finance_offer(w, p, best, best.ask, p.giro, 10, 2.0)
	print("Einsteiger, günstigstes Objekt %s: %s" % [Money.fmt(best.ask), off["msg"]])
	_check(not off["ok"], "Bank finanziert Einsteiger ohne Eigenkapital")
	var r := w.act("re_buy", {"id": best.id, "price": Money.eur(best.ask), "equity": 1000.0})
	_check(not r["ok"], "Kauf ohne Finanzierung möglich")
	w.dispose()


func _test_purchase_and_costs() -> void:
	var w := _world()
	var p := _rich(w)
	var m := w.real_estate
	var l := _flat(w, true)
	var nk := m.purchase_costs(l, l.ask)
	var c := m.city(l.city)
	_check(int(nk["grest"]) == roundi(l.ask * float(c["grest_pct"]) / 100.0), "Grunderwerbsteuer falsch")
	_check(int(nk["notar"]) == roundi(l.ask * 0.02), "Notarkosten falsch")
	var giro0 := p.giro
	var nw0 := p.net_worth(w)
	# Zu niedriges Angebot wird abgelehnt
	var low := w.act("re_buy", {"id": l.id, "price": Money.eur(l.ask) * 0.8, "equity": 100000.0})
	_check(not low["ok"] and m.listing(l.id) != null, "Zu niedriges Angebot angenommen")
	var price := l.ask
	var r := _buy(w, l, 0.2)
	_check(r["ok"], "Kauf fehlgeschlagen: " + str(r["msg"]))
	_check(m.listing(l.id) == null and p.re.properties.size() == 1, "Objekt nicht übertragen")
	var pr := p.re.properties[0]
	var total := price + int(nk["total"])
	var loan: Dictionary = pr.loan
	_check(int(loan["principal"]) == total - (giro0 - p.giro), "Darlehen ≠ Kaufpreis + Nebenkosten − Eigenkapital")
	_check(int(loan["payment"]) == roundi(int(loan["principal"]) * (float(loan["rate"]) + 2.0) / 1200.0), "Annuität falsch")
	_check(p.net_worth(w) - nw0 == m.value_of(pr) - total, "Nettovermögen nach Kauf: Nebenkosten nicht korrekt verbucht")
	_check(pr.building_basis == roundi(total * float(c["building_share"])) and is_equal_approx(pr.afa_rate, 0.02), "AfA-Grundlage falsch")
	print("Kauf %s: Preis %s, Nebenkosten %s, Darlehen %s zu %s, Rate %s" % [pr.title(m.types, m.cities), Money.fmt(price),
			Money.fmt(int(nk["total"])), Money.fmt(int(loan["principal"])), Money.pct(float(loan["rate"])), Money.fmt(int(loan["payment"]))])
	# Monatsabrechnung auf den Cent (Monat ohne Jahreswechsel)
	while w.calendar.month == 1:
		w.step_day()
	while w.calendar.day != 25:
		w.step_day()
	var g0 := p.giro
	while w.calendar.day != 2:
		w.step_day()
	var lm := p.last_month
	var expect := g0 + int(lm["income"]) - int(lm["fixed"]) - int(lm["loans"]) + int(lm["interest"]) + int(lm["events"]) \
			+ int(lm["rent"]) - int(lm["re_costs"]) - int(lm["mortgage"])
	_check(absi(p.giro - expect) <= 2, "Monatsabrechnung mit Immobilie stimmt nicht: %d statt %d" % [p.giro, expect])
	w.dispose()


func _test_rent_and_tax() -> void:
	var w := _world(8)
	var p := _rich(w)
	var l := _flat(w, true)
	var r := _buy(w, l, 0.1)
	_check(r["ok"], "Kauf: " + str(r["msg"]))
	var pr := p.re.properties[0]
	var year := w.calendar.year
	while w.calendar.year == year or w.calendar.day < 2:
		w.step_day()
	var vl := p.re.vv_last
	var afa_m := roundi(pr.building_basis * pr.afa_rate / 12.0)
	print("V+V %d: Miete %s, Zinsen %s, Kosten %s, AfA %s → %s" % [year, Money.fmt(int(vl["rent"])), Money.fmt(int(vl["interest"])),
			Money.fmt(int(vl["costs"])), Money.fmt(int(vl["afa"])), Money.fmt(p.re.vv_result(vl))])
	_check(int(vl["afa"]) == afa_m * 12, "AfA nicht 12 × Monatsbetrag: %d" % int(vl["afa"]))
	_check(int(vl["interest"]) > 0, "Zinsen nicht als Werbungskosten erfasst")
	var a := p.last_assessment
	_check(not a.is_empty() and int(a["vv"]) == p.re.vv_result(vl), "Steuerbescheid ohne V+V")
	if not a.is_empty():
		var c := w.country
		var z0 := Money.eur(int(a["zve_salary"]))
		var z1 := maxf(0.0, z0 + Money.eur(int(a["vv"])))
		var t0 := c.income_tax_year(z0)
		var t1 := c.income_tax_year(z1)
		var t := Money.c(t1 - t0 + c.soli_on_income_tax(t1) - c.soli_on_income_tax(t0))
		_check(absi(int(a["tax"]) - t) <= 2, "Steuer aus V+V falsch: %d statt %d" % [int(a["tax"]), t])
		print("Steuerbescheid: zvE Lohn %s, Steuer %s" % [Money.fmt(int(a["zve_salary"])), Money.fmt(int(a["tax"]))])
	w.dispose()


func _test_self_use() -> void:
	var w := _world(9)
	var p := _rich(w)
	var l := _flat(w, false)
	_check(_buy(w, l, 0.3)["ok"], "Kauf leere Wohnung")
	var pr := p.re.properties[0]
	var fc0 := p.fixed_costs(w)
	var r := w.act("re_self_use", {"id": pr.id, "on": true})
	_check(r["ok"], "Einzug: " + str(r["msg"]))
	_check(fc0 - p.fixed_costs(w) == p.rent_saving(w) and p.rent_saving(w) > 0, "Miete entfällt bei Eigennutzung nicht")
	w.run_days(65)
	_check(pr.occupied == 0 and int(p.re.vv["rent"]) == 0 and int(p.re.vv["afa"]) == 0, "Eigennutzung erzeugt V+V-Einkünfte")
	_check(p.re.tax_free_sale(w, pr), "Eigengenutzte Wohnung nicht steuerfrei verkaufbar")
	_check(not w.act("re_self_use", {"id": pr.id, "on": true})["ok"], "Doppelter Einzug möglich")
	w.dispose()


func _test_rent_increase() -> void:
	var w := _world(10)
	var p := _rich(w)
	var m := w.real_estate
	var l := _flat(w, true)
	var spiegel := m.mietspiegel_m2(l)
	l.rent_m2 = snappedf(spiegel * 0.7, 0.01)
	var today := w.calendar.day_index
	l.last_rent_change = today - 2000
	l.rent_hist = [[today - 2000, l.rent_m2]]
	_check(_buy(w, l, 0.2)["ok"], "Kauf vermietete Wohnung")
	var pr := p.re.properties[0]
	var old := pr.rent_m2
	var r := w.act("re_rent_up", {"id": pr.id})
	var tight := bool(m.city(pr.city)["tight"])
	print("Mieterhöhung %s: %s → %s €/m² (Mietspiegel %s, %s)" % [m.city_name(pr.city), Money.num(old), Money.num(pr.rent_m2),
			Money.num(spiegel), "Kappung 15 %" if tight else "Kappung 20 %"])
	_check(r["ok"], "Mieterhöhung abgelehnt: " + str(r["msg"]))
	_check(pr.rent_m2 <= old * (1.15 if tight else 1.2) + 0.011 and pr.rent_m2 <= m.mietspiegel_m2(pr) + 0.011, "Kappungsgrenze/Mietspiegel verletzt")
	_check(not w.act("re_rent_up", {"id": pr.id})["ok"], "Zweite Mieterhöhung sofort möglich")
	w.dispose()


func _test_sale_tax() -> void:
	var w := _world(12)
	var p := _rich(w)
	var m := w.real_estate
	var l := _flat(w, true)
	_check(_buy(w, l, 0.3)["ok"], "Kauf 1")
	var pr := p.re.properties[0]
	w.run_days(40)
	m.city(pr.city)["price"] = float(m.city(pr.city)["price"]) * 1.4
	var g0 := p.private_gains_year
	var r := w.act("re_sell_now", {"id": pr.id})
	_check(r["ok"] and p.re.properties.is_empty(), "Sofortverkauf: " + str(r["msg"]))
	_check(p.private_gains_year - g0 == int(p.re.sales[-1]["gain"]) and int(p.re.sales[-1]["gain"]) > 0 and not bool(p.re.sales[-1]["free"]),
			"Gewinn unter 10 Jahren nicht steuerpflichtig")
	print("Verkauf nach 40 Tagen: Gewinn %s steuerpflichtig" % Money.fmt(int(p.re.sales[-1]["gain"])))
	# Nach 10 Jahren steuerfrei
	var l2 := _flat(w, true)
	_check(_buy(w, l2, 0.3)["ok"], "Kauf 2")
	var pr2 := p.re.properties[0]
	pr2.purchase_day -= 3700
	pr2.loan["start_day"] = int(pr2.loan["start_day"]) - 3700
	var g1 := p.private_gains_year
	r = w.act("re_sell_now", {"id": pr2.id})
	_check(r["ok"] and p.private_gains_year == g1 and bool(p.re.sales[-1]["free"]), "Verkauf nach 10 Jahren nicht steuerfrei")
	w.dispose()


func _test_refinance() -> void:
	var w := _world(14)
	var p := _rich(w)
	var l := _flat(w, true)
	_check(_buy(w, l, 0.2, 5)["ok"], "Kauf mit 5 Jahren Zinsbindung")
	var pr := p.re.properties[0]
	pr.loan["bind_end"] = w.calendar.day_index + 3
	w.run_days(40)
	_check(not pr.loan.is_empty() and int(pr.loan["bind_end"]) > w.calendar.day_index + 3000 and int(pr.loan["bind_years"]) == 10, "Keine Anschlussfinanzierung")
	w.dispose()


func _test_foreclosure() -> void:
	var w := _world(15)
	var p := _rich(w)
	var l := _flat(w, true)
	_check(_buy(w, l, 0.1)["ok"], "Kauf für Zwangsversteigerung")
	p.giro = -Money.c(500000.0)
	p.employed = false
	var months := 0
	while not p.re.properties.is_empty() and months < 6:
		w.run_days(31)
		months += 1
	print("Zwangsversteigerung nach %d Monaten, Bonität %.0f, Insolvenz %s" % [months, p.score, "ja" if p.insolvent else "nein"])
	_check(p.re.properties.is_empty(), "Keine Zwangsversteigerung nach geplatzten Raten")
	w.dispose()


## Gleiche Startlage + gleiche Aktionen = gleiche Welt (Grundlage für Speichern per Wiederholung)
func _test_save_replay() -> void:
	var nws: Array[int] = []
	for k in 2:
		var w := _world(21)
		var p := _rich(w)
		var l := _flat(w, true)
		_buy(w, l, 0.2)
		var l2 := _flat(w, false)
		_buy(w, l2, 0.25)
		w.run_days(200)
		w.act("re_rent_level", {"id": l.id, "level": 1.1})
		w.act("re_sell", {"id": l2.id, "price": Money.eur(w.real_estate.value_of(l2))})
		w.run_days(800)
		nws.append(p.net_worth(w))
		_check(w.action_log.size() >= 3, "Immobilienaktionen nicht protokolliert")
		w.dispose()
	_check(nws[0] == nws[1], "Immobilien nicht deterministisch: %d vs %d" % [nws[0], nws[1]])
	print("Determinismus: Nettovermögen nach 1.000 Tagen %s" % Money.fmt(nws[0]))


## Echtes Speichern/Laden im Testmodus mit Immobilienkauf, Mieterhöhung und Verkaufsinserat
func _test_save_load_test_start() -> void:
	var w := GameWorld.new()
	w.setup(31)
	w.add_player("Test", "res://data", true)
	var p := w.player
	_check(p.giro >= Money.c(200000.0), "Testmodus ohne Startkapital")
	# Unverändertes Angebot (nur Aktionen werden beim Laden wiederholt)
	var l: Property = null
	for x in w.real_estate.listings:
		if x.type == "wohnung" and (l == null or x.ask < l.ask):
			l = x
	var r := _buy(w, l, 0.25)
	_check(r["ok"], "Kauf im Testmodus: " + str(r["msg"]))
	w.run_days(400)
	if not p.re.properties.is_empty():
		var id := p.re.properties[0].id
		w.act("re_auto_rent", {"id": id, "on": false})
		w.act("re_sell", {"id": id, "price": Money.eur(w.real_estate.value_of(p.re.properties[0])) * 1.3})
	w.run_days(200)
	var res := SaveGame.save(w, "_test_re")
	_check(res["ok"], "Speichern: " + str(res["msg"]))
	var w2 := SaveGame.load_slot("_test_re")
	_check(w2 != null and w2.test_start, "Laden im Testmodus fehlgeschlagen")
	if w2 != null:
		_check(w2.player.net_worth(w2) == p.net_worth(w), "Nettovermögen nach Laden abweichend: %d vs %d" % [w2.player.net_worth(w2), p.net_worth(w)])
		_check(w2.player.re.properties.size() == p.re.properties.size(), "Immobilien nach Laden abweichend")
		print("Speichern/Laden Testmodus: %d Objekt(e), Nettovermögen %s" % [w2.player.re.properties.size(), Money.fmt(w2.player.net_worth(w2))])
		w2.dispose()
	DirAccess.remove_absolute(SaveGame.SAVE_DIR + "/_test_re.json")
	w.dispose()
