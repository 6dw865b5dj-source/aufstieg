extends SceneTree
## Headless-Tests Ebene 2 (Kleingewerbe): Gründung, Businessplan, Gründerkredit, Betrieb,
## Personal, Umsatzsteuer, Kleinunternehmer, EÜR, Gewerbesteuer, Einkommensteuer, Haftung,
## Gründungszuschuss, Krankenversicherung, Verkauf, Speichern/Laden.
## Aufruf: godot --headless --path <projekt> -s res://tests/test_business.gd

var _fail: Array[String] = []
var _passed := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_fail.append(msg)


func _init() -> void:
	_test_beginner()
	_test_found_and_books()
	_test_vat_and_small_business()
	_test_year_end_taxes()
	_test_loan()
	_test_staff_and_sale()
	_test_liability()
	_test_social()
	_test_save_load()
	print("")
	print("Gewerbetests: %d bestanden, %d fehlgeschlagen" % [_passed, _fail.size()])
	for f in _fail:
		print("FEHLER: " + f)
	quit(0 if _fail.is_empty() else 1)


func _world(seed_value: int = 5, rich: bool = true) -> GameWorld:
	var w := GameWorld.new()
	w.setup(seed_value)
	w.add_player("Test")
	if rich:
		w.player.giro = Money.c(250000.0)
	return w


func _to_month_start(w: GameWorld) -> void:
	w.run_days(1)
	while w.calendar.day != 1:
		w.step_day()


func _true_equity(e: Enterprise) -> int:
	return e.equity() - e.vat_due


func _test_beginner() -> void:
	var w := _world(5, false)
	var p := w.player
	var off := p.biz.founding_offer(w, p, "online", "neustadt", 0)
	print("Einsteiger Onlineshop: %s (Bedarf %s)" % [off["msg"], Money.fmt(int(off["inv"]["total"]))])
	_check(not off["ok"], "Einsteiger kann ohne Kapital gründen")
	_check(not w.act("biz_price", {"id": 1, "level": 1.1})["ok"], "Aktion ohne Gewerbe möglich")
	w.dispose()


func _test_found_and_books() -> void:
	var w := _world()
	var p := w.player
	p.employed = false
	var e := p.biz
	var nw0 := p.net_worth(w)
	var giro0 := p.giro
	var off := e.founding_offer(w, p, "kiosk", "neustadt", 0)
	var r := w.act("biz_found", {"type": "kiosk", "city": "neustadt", "loan": 0.0, "staff": true})
	_check(r["ok"], "Gründung Kiosk: " + str(r["msg"]))
	_check(e.registered and e.businesses.size() == 1, "Betrieb fehlt")
	var inv: Dictionary = off["inv"]
	_check(giro0 - p.giro == int(inv["total"]), "Eigenkapital nicht vom Girokonto abgebucht")
	_check(p.net_worth(w) - nw0 == -int(inv["permit"]), "Nettovermögen nach Gründung: nur Gebühren dürfen fehlen (%d)" % (p.net_worth(w) - nw0 + int(inv["permit"])))
	var b := e.businesses[0]
	print("Kiosk Neustadt: Personal %d (%s), Geschäftskonto %s" % [b.staff.size(), off["forecast"]["staff_text"], Money.fmt(e.cash)])
	_check(b.owner_works and not b.staff.is_empty(), "Inhaber/Personal laut Plan fehlt")
	# Buchhaltung: Veränderung des Eigenkapitals = EÜR-Gewinn (11 Monate ohne Jahreswechsel)
	_to_month_start(w)
	var max_err := 0
	for m in 10:
		var eq0 := _true_equity(e)
		var pr0 := Enterprise.eur_profit(e.eur)
		var draws0 := 0
		_to_month_start(w)
		var d := (_true_equity(e) - eq0) - (Enterprise.eur_profit(e.eur) - pr0)
		max_err = maxi(max_err, absi(d))
		_check(Money.c(e.hist_profit[e.hist_profit.size() - 1]) == Enterprise.eur_profit(e.eur) - pr0, "Monatsgewinn ≠ EÜR")
	print("Buchhaltung Gewerbe: max. Abweichung Eigenkapital/EÜR %d Cent" % max_err)
	_check(max_err <= 20, "Eigenkapital und EÜR laufen auseinander: %d Cent" % max_err)
	_check(b.hist_revenue.size() >= 10 and b.hist_revenue[b.hist_revenue.size() - 1] > 0.0, "Kein Umsatz")
	# Ruf baut sich auf
	_check(b.rep > 0.3, "Ruf baut sich nicht auf: %.2f" % b.rep)
	# Selbstständige suchen keinen Job
	_check(not p.employed, "Selbstständiger hat sich einen Job gesucht")
	w.dispose()


func _test_vat_and_small_business() -> void:
	var w := _world(6)
	var p := w.player
	p.employed = false
	var e := p.biz
	w.act("biz_found", {"type": "cafe", "city": "hafenstadt", "loan": 0.0, "staff": true})
	_check(e.kleinunternehmer, "Gründung startet nicht als Kleinunternehmer")
	var switched := -1
	for m in 6:
		_to_month_start(w)
		if switched < 0 and not e.kleinunternehmer:
			switched = m + 1
	print("Café Hafenstadt: Kleinunternehmerregelung endet nach %d Monat(en), Umsatz %s" % [switched, Money.fmt(e.revenue_year)])
	_check(switched > 0, "Kleinunternehmergrenze 25.000 € im Gründungsjahr greift nicht")
	# Quartalsende: Umsatzsteuer abgeführt
	while w.calendar.month != 7 or w.calendar.day != 2:
		w.step_day()
	_check(e.vat_due == 0, "Umsatzsteuer zum Quartalsende nicht abgeführt: %d" % e.vat_due)
	var paid := false
	for n in w.news:
		if str(n["text"]).begins_with("Umsatzsteuer-Voranmeldung"):
			paid = true
	_check(paid, "Keine Umsatzsteuer-Voranmeldung")
	w.dispose()


func _test_year_end_taxes() -> void:
	var w := _world(7)
	var p := w.player
	p.employed = false
	var e := p.biz
	w.act("biz_found", {"type": "repair", "city": "neustadt", "loan": 0.0, "staff": false})
	var year := w.calendar.year
	while w.calendar.year == year or w.calendar.day < 2:
		w.step_day()
	var el := e.eur_last
	var a := p.last_assessment
	var profit := int(el["profit"])
	var ertrag := floorf(maxf(0.0, Money.eur(profit) - 24500.0) / 100.0) * 100.0
	var gewst := Money.c(ertrag * 0.035 * 400.0 / 100.0)
	print("Jahr %d Reparatur: Umsatz %s, Gewinn %s, Gewerbesteuer %s, ESt-Bescheid %s (Anrechnung %s), Vorauszahlung %s/Quartal" % [
			year, Money.fmt(int(el["revenue"])), Money.fmt(profit), Money.fmt(int(el["gewst"])), Money.fmt(int(a.get("tax", 0))),
			Money.fmt(int(a.get("credit", 0))), Money.fmt(p.est_prepay)])
	_check(absi(int(el["gewst"]) - gewst) <= 1, "Gewerbesteuer falsch: %d statt %d" % [int(el["gewst"]), gewst])
	_check(not a.is_empty() and int(a["business"]) == profit, "Gewerbegewinn fehlt im Steuerbescheid")
	if not a.is_empty():
		_check(int(a["credit"]) <= roundi(int(el["mess"]) * 4.0) + 1 and int(a["credit"]) <= int(el["gewst"]), "Anrechnung zu hoch")
		if profit > Money.c(30000.0):
			_check(int(a["tax"]) > 0 and p.est_prepay > 0, "Keine Steuer/Vorauszahlung bei Gewinn")
	w.dispose()


func _test_loan() -> void:
	var w := _world(8)
	var p := w.player
	p.employed = false
	var e := p.biz
	var inv := e.investment(w, "cafe", "altheim")
	var off := e.founding_offer(w, p, "cafe", "altheim", roundi(int(inv["total"]) * 0.9))
	print("Café Altheim mit 90 %% Kredit: %s" % off["msg"])
	_check(not off["ok"], "Förderbank finanziert untragfähigen Businessplan")
	var too_much := e.founding_offer(w, p, "kiosk", "bergau", int(e.investment(w, "kiosk", "bergau")["total"]))
	_check(not too_much["ok"], "100 % Kredit genehmigt")
	inv = e.investment(w, "kiosk", "bergau")
	var loan := roundi(int(inv["total"]) * 0.5)
	var r := w.act("biz_found", {"type": "kiosk", "city": "bergau", "loan": Money.eur(loan), "staff": true})
	print("Kiosk Bergau mit Kredit: %s" % r["msg"])
	_check(r["ok"] and e.loans.size() == 1, "Gründerkredit nicht ausgezahlt: " + str(r["msg"]))
	if r["ok"]:
		var bal0 := int(e.loans[0]["balance"])
		_to_month_start(w)
		_to_month_start(w)
		_check(int(e.loans[0]["balance"]) == bal0, "In der tilgungsfreien Zeit wurde getilgt")
		_check(int(e.eur["interest"]) > 0, "Kreditzinsen nicht in der EÜR")
	w.dispose()


func _test_staff_and_sale() -> void:
	var w := _world(9)
	var p := w.player
	p.employed = false
	var e := p.biz
	w.act("biz_found", {"type": "online", "city": "neustadt", "loan": 0.0, "staff": false})
	var b := e.businesses[0]
	var cash0 := e.cash
	var r := w.act("biz_hire", {"id": b.id, "kind": "minijob"})
	_check(r["ok"] and b.staff.size() == 1 and e.cash < cash0, "Einstellung: " + str(r["msg"]))
	var sid := int(b.staff[0]["id"])
	_check(w.act("biz_fire", {"id": b.id, "staff": sid})["ok"] and b.staff.is_empty(), "Kündigung fehlgeschlagen")
	_check(w.act("biz_price", {"id": b.id, "level": 0.9})["ok"] and is_equal_approx(b.price_level, 0.9), "Preis nicht gesetzt")
	_check(w.act("biz_marketing", {"id": b.id, "amount": 2500.0})["ok"] and b.marketing == 2500.0, "Marketing nicht gesetzt")
	var q0 := b.quality
	_check(w.act("biz_deposit", {"amount": 5000.0})["ok"], "Einlage fehlgeschlagen")
	_check(w.act("biz_upgrade", {"id": b.id})["ok"] and b.quality > q0 and b.assets.size() == 2, "Modernisierung fehlgeschlagen")
	_check(not w.act("biz_sell", {"id": b.id})["ok"], "Verkauf in den ersten 6 Monaten möglich")
	for m in 14:
		_to_month_start(w)
	var val := e.sale_value(w, p, b)
	var c1 := e.cash
	var g0 := int(e.eur["gains"])
	r = w.act("biz_sell", {"id": b.id})
	print("Onlineshop nach 14 Monaten verkauft: %s (Gewinn 12 M. %s)" % [Money.fmt(val), Money.fmt(Money.c(b.profit_12m()))])
	_check(r["ok"] and e.businesses.is_empty() and e.cash - c1 == val, "Verkauf: " + str(r["msg"]))
	_check(int(e.eur["gains"]) - g0 == val - (b.equipment_book() + b.stock), "Veräußerungsgewinn falsch gebucht")
	# Entnahme
	var gi := p.giro
	_check(w.act("biz_draw", {"amount": 1000.0})["ok"] and p.giro - gi == Money.c(1000.0), "Entnahme fehlgeschlagen")
	w.dispose()


func _test_liability() -> void:
	var w := _world(10)
	var p := w.player
	w.act("biz_found", {"type": "kiosk", "city": "altheim", "loan": 0.0, "staff": true})
	var e := p.biz
	e.cash = -Money.c(50000.0)
	var g0 := p.giro
	_to_month_start(w)
	_check(e.cash >= -e.overdraft_limit() and p.giro < g0 - Money.c(40000.0), "Persönliche Haftung greift nicht (Geschäftskonto %s)" % Money.fmt(e.cash))
	w.dispose()


func _test_social() -> void:
	# Grundsicherung nur bei Bedürftigkeit
	var w := _world(11)
	var p := w.player
	p.employed = false
	_check(p.net_income_month(w) == 0, "Grundsicherung trotz Vermögen")
	p.giro = Money.c(2000.0)
	_check(p.net_income_month(w) > 0, "Keine Grundsicherung bei Bedürftigkeit")
	# Gründungszuschuss aus dem Arbeitslosengeld
	p.giro = Money.c(200000.0)
	p.alg_months_left = 8
	p.alg_amount = Money.c(1100.0)
	var r := w.act("biz_found", {"type": "online", "city": "neustadt", "loan": 0.0, "staff": false})
	_check(r["ok"] and p.gz_months == 6 and p.net_income_month(w) == Money.c(1400.0), "Gründungszuschuss falsch")
	_to_month_start(w)
	_check(int(p.last_month["social"]) > 0, "Selbstständige zahlen keine Krankenversicherung")
	_check(p.gz_months == 5, "Gründungszuschuss läuft nicht ab")
	w.dispose()
	# Mit Job: keine eigene Krankenversicherung
	var w2 := _world(12)
	w2.act("biz_found", {"type": "online", "city": "bergau", "loan": 0.0, "staff": false})
	_to_month_start(w2)
	_check(int(w2.player.last_month["social"]) == 0, "Nebengewerbe mit Job zahlt Krankenversicherung")
	_check(w2.player.employed, "Nebenberuflich: Job verloren")
	w2.dispose()


## Echtes Speichern/Laden (Testmodus) mit Gründung, Einstellungen, Preis, Marketing, Entnahme
func _test_save_load() -> void:
	var w := GameWorld.new()
	w.setup(33)
	w.add_player("Test", "res://data", true)
	var p := w.player
	var r := w.act("biz_found", {"type": "foodtruck", "city": "bergau", "loan": 20000.0, "staff": true})
	_check(r["ok"], "Gründung im Testmodus: " + str(r["msg"]))
	w.run_days(120)
	var b := p.biz.businesses[0]
	w.act("biz_price", {"id": b.id, "level": 1.1})
	w.act("biz_marketing", {"id": b.id, "amount": 600.0})
	w.act("biz_hire", {"id": b.id, "kind": "minijob"})
	w.act("biz_auto_draw", {"amount": 1500.0})
	w.run_days(500)
	var res := SaveGame.save(w, "_test_biz")
	_check(res["ok"], "Speichern: " + str(res["msg"]))
	var w2 := SaveGame.load_slot("_test_biz")
	_check(w2 != null, "Laden fehlgeschlagen")
	if w2 != null:
		_check(w2.player.net_worth(w2) == p.net_worth(w), "Nettovermögen nach Laden abweichend: %d vs %d" % [w2.player.net_worth(w2), p.net_worth(w)])
		_check(w2.player.biz.cash == p.biz.cash, "Geschäftskonto nach Laden abweichend")
		print("Speichern/Laden Gewerbe: Geschäftskonto %s, Nettovermögen %s" % [Money.fmt(w2.player.biz.cash), Money.fmt(w2.player.net_worth(w2))])
		w2.dispose()
	DirAccess.remove_absolute(SaveGame.SAVE_DIR + "/_test_biz.json")
	w.dispose()
