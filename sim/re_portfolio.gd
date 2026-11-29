class_name RealEstatePortfolio
extends RefCounted
## Immobilien des Spielers: Kauf mit Baufinanzierung, Vermietung, Bewirtschaftung,
## Sanierung, Eigennutzung, Verkauf und die Einkünfte aus Vermietung und Verpachtung.
## Hält keine Referenz auf den Spieler (kein Referenzzyklus); er wird übergeben.

const MIN_LOAN := 20000.0
const MIN_SCORE := 65.0
const SONDER_PCT := 0.05  ## kostenlose Sondertilgung je Kalenderjahr (Anteil am Darlehen)
const QUICK_SALE := 0.82  ## Sofortverkauf an einen Investor (Anteil am Marktwert)
const SALE_COST_PCT := 2.0  ## Verkaufskosten (Makleranteil, Unterlagen)
const SPECULATION_DAYS := 3652  ## 10 Jahre
const RENT_STEP_DAYS := 456  ## 15 Monate zwischen Mieterhöhungen
const BANK_RENT_SHARE := 0.75  ## Anteil der Mieten, den die Bank in der Haushaltsrechnung ansetzt
const VACANT_COST_M2 := 2.8  ## Nebenkosten leerstehender Flächen je m² und Monat
const MAX_OFFERS := 3

var properties: Array[Property] = []
var vv := {"rent": 0, "interest": 0, "costs": 0, "afa": 0}  ## laufendes Jahr (Cent)
var vv_last: Dictionary = {}
var sales: Array[Dictionary] = []


func find(id: int) -> Property:
	for p in properties:
		if p.id == id:
			return p
	return null


func value(w: GameWorld) -> int:
	var v := 0
	for p in properties:
		v += w.real_estate.value_of(p)
	return v


func debt() -> int:
	var d := 0
	for p in properties:
		if not p.loan.is_empty():
			d += int(p.loan["balance"]) + int(p.loan["arrears"])
	return d


func arrears() -> int:
	var d := 0
	for p in properties:
		if not p.loan.is_empty():
			d += int(p.loan["arrears"])
	return d


func payments() -> int:
	var s := 0
	for p in properties:
		if not p.loan.is_empty():
			s += int(p.loan["payment"])
	return s


func rents_month() -> int:
	var s := 0
	for p in properties:
		s += p.rent_month()
	return s


func self_used() -> Property:
	for p in properties:
		if p.self_use:
			return p
	return null


func vv_result(d: Dictionary) -> int:
	return int(d.get("rent", 0)) - int(d.get("interest", 0)) - int(d.get("costs", 0)) - int(d.get("afa", 0))


## Erwartete Monatsmiete eines Objekts für die Bank (Ist-Miete plus Leerstand zur Marktmiete)
func expected_rent(w: GameWorld, p: Property) -> int:
	var m := w.real_estate.max_new_rent_m2(p)
	return Money.c((p.rent_m2 * p.occupied + m * p.vacant_units()) * p.unit_size())


## Laufende, nicht umlegbare Kosten je Monat (Cent, ohne Schäden)
func running_costs(w: GameWorld, p: Property) -> int:
	var t: Dictionary = w.real_estate.types[p.type]
	var infl := w.macro.cpi
	var maint := p.size * (7.0 + minf(p.age(w.calendar.year), 60.0) * 0.08) / 12.0 * infl
	var mgmt := p.units * float(t["mgmt_unit_eur"]) * infl + float(t["mgmt_pct"]) * Money.eur(p.rent_month())
	var vac := 0.0 if p.self_use else p.vacant_units() * p.unit_size() * VACANT_COST_M2 * infl
	return Money.c(maint + mgmt + vac)


static func afa_rate_for(year_built: int) -> float:
	if year_built >= 2023:
		return 0.03
	if year_built < 1925:
		return 0.025
	return 0.02


# ================================================================ Aktionen

func handle(w: GameWorld, pl: Player, type: String, a: Dictionary) -> Dictionary:
	match type:
		"re_buy":
			return buy(w, pl, int(a["id"]), Money.c(float(a["price"])), Money.c(float(a["equity"])),
					int(a.get("bind", 10)), float(a.get("tilgung", 2.0)))
		"re_sell":
			return list_for_sale(w, int(a["id"]), Money.c(float(a["price"])))
		"re_cancel_sale":
			return cancel_sale(int(a["id"]))
		"re_sell_now":
			return sell_now(w, pl, int(a["id"]))
		"re_rent_up":
			return rent_increase(w, pl, int(a["id"]))
		"re_renovate":
			return renovate(w, pl, int(a["id"]))
		"re_self_use":
			return set_self_use(w, int(a["id"]), bool(a["on"]))
		"re_repay":
			return repay(w, pl, int(a["id"]), Money.c(float(a["amount"])))
		"re_rent_level":
			return set_rent_level(int(a["id"]), float(a["level"]))
		"re_auto_rent":
			var pa := find(int(a["id"]))
			if pa == null:
				return Player._fail("Objekt nicht gefunden.")
			pa.auto_rent = bool(a["on"])
			return Player._ok("Automatische Mieterhöhung durch die Hausverwaltung %s." % ("eingeschaltet" if pa.auto_rent else "ausgeschaltet"))
	return Player._fail("Unbekannte Aktion: " + type)


## Finanzierungsangebot der Bank für einen Kauf. Bucht nichts.
func finance_offer(w: GameWorld, pl: Player, p: Property, price: int, equity: int, bind: int, tilgung: float) -> Dictionary:
	var m := w.real_estate
	var nk := m.purchase_costs(p, price)
	var total := price + int(nk["total"])
	equity = clampi(equity, 0, total)
	var loan := total - equity
	var res := {"ok": false, "costs": nk, "total": total, "equity": equity, "loan": loan, "rate": 0.0,
			"payment": 0, "ltv": float(loan) / maxf(float(price), 1.0), "interest": 0}
	if not bind_ok(bind) or tilgung < 1.0 or tilgung > 4.0:
		res["msg"] = "Ungültige Zinsbindung oder Tilgung."
		return res
	if equity > pl.giro:
		res["msg"] = "Das Eigenkapital von %s liegt nicht auf deinem Girokonto (Guthaben %s)." % [Money.fmt(equity), Money.fmt(maxi(pl.giro, 0))]
		return res
	var rent_new := expected_rent(w, p)
	var cost_new := running_costs(w, p)
	var can_move_in := p.type == "wohnung" and p.occupied == 0 and self_used() == null
	res["rent"] = rent_new
	res["running"] = cost_new
	if loan == 0:
		res["ok"] = true
		res["msg"] = "Kauf ohne Darlehen: %s inkl. Nebenkosten." % Money.fmt(total)
		res["cashflow"] = rent_new - cost_new
		return res
	if loan < Money.c(MIN_LOAN):
		res["msg"] = "Baudarlehen gibt es ab %s. Bring mehr Eigenkapital ein oder kaufe ohne Darlehen." % Money.fmt(Money.c(MIN_LOAN))
		return res
	if pl.score < MIN_SCORE:
		res["msg"] = "Abgelehnt: Für eine Baufinanzierung brauchst du mindestens Bonität %d (aktuell %d)." % [roundi(MIN_SCORE), roundi(pl.score)]
		return res
	var ltv: float = res["ltv"]
	if ltv > 1.1:
		res["msg"] = "Abgelehnt: Die Bank finanziert höchstens den Kaufpreis plus Nebenkosten."
		return res
	if ltv > 1.0 and (pl.score < 90.0 or not pl.employed):
		res["msg"] = "Abgelehnt: Die Bank verlangt Eigenkapital mindestens für die Nebenkosten (%s). Vollfinanzierung nur mit Bonität ab 90 und Job." % Money.fmt(int(nk["total"]))
		return res
	var rate := m.mortgage_rate(w, bind, ltv, pl.score)
	var payment := roundi(loan * (rate + tilgung) / 1200.0)
	res["rate"] = rate
	res["payment"] = payment
	res["interest"] = roundi(loan * rate / 1200.0)
	res["cashflow"] = rent_new - cost_new - payment
	# Haushaltsrechnung: Einkommen + 75 % der Mieten − Lebenshaltung − Raten
	var income := pl.net_income_month(w) if pl.employed else 0
	var base := income + roundi(BANK_RENT_SHARE * rents_month()) - pl.fixed_costs(w) - pl.loan_payments() - payments() - cost_new
	var avail := base + roundi(BANK_RENT_SHARE * rent_new)
	if can_move_in:
		avail = maxi(avail, base + pl.rent_saving(w))  # Eigennutzung: Die eigene Miete entfällt
	res["avail"] = avail
	if payment > avail:
		res["msg"] = "Abgelehnt: Die Rate von %s übersteigt deinen Spielraum laut Haushaltsrechnung (%s). Mehr Eigenkapital, längere Tilgung oder ein günstigeres Objekt helfen." % [
				Money.fmt(payment), Money.fmt(maxi(avail, 0))]
		return res
	res["ok"] = true
	res["msg"] = "Finanzierung möglich: Darlehen %s zu %s (%d Jahre fest), Rate %s." % [
			Money.fmt(loan), Money.pct(rate), bind, Money.fmt(payment)]
	return res


static func bind_ok(bind: int) -> bool:
	return RealEstateMarket.BINDINGS.has(bind)


func buy(w: GameWorld, pl: Player, id: int, price: int, equity: int, bind: int, tilgung: float) -> Dictionary:
	var m := w.real_estate
	var p := m.listing(id)
	if p == null:
		return Player._fail("Das Objekt ist nicht mehr im Angebot.")
	price = mini(price, p.ask)
	if price < p.reserve:
		p.offers += 1
		if p.offers >= MAX_OFFERS:
			p.reserve = p.ask
			return Player._fail("Der Verkäufer lehnt ab und verhandelt nicht weiter – nur noch zum Angebotspreis von %s." % Money.fmt(p.ask))
		p.reserve = mini(roundi(p.reserve * 1.01), p.ask)
		return Player._fail("Der Verkäufer lehnt dein Angebot über %s ab. (Noch %d Versuch%s)" % [
				Money.fmt(price), MAX_OFFERS - p.offers, "" if MAX_OFFERS - p.offers == 1 else "e"])
	var off := finance_offer(w, pl, p, price, equity, bind, tilgung)
	if not off["ok"]:
		return off
	var total: int = off["total"]
	var loan: int = off["loan"]
	pl.giro -= total - loan
	m.remove_listing(p)
	var today := w.calendar.day_index
	p.purchase_day = today
	p.purchase_price = price
	p.acq_cost = total
	p.building_basis = roundi(total * float(m.city(p.city)["building_share"]))
	p.afa_rate = afa_rate_for(p.year_built)
	p.listed_until = 0
	p.ask = 0
	if loan > 0:
		p.loan = {"principal": loan, "balance": loan, "rate": float(off["rate"]), "tilgung": tilgung,
				"payment": int(off["payment"]), "bind_years": bind, "bind_end": today + roundi(bind * 365.25),
				"start_day": today, "sonder_year": w.calendar.year, "sonder_used": 0, "arrears": 0, "missed": 0}
		pl.score = maxf(0.0, pl.score - 1.0)
	properties.append(p)
	var nk: Dictionary = off["costs"]
	pl._log(w, "immobilie", "", 0, 0.0, int(nk["total"]), 0, -(total - loan), "Kauf %s" % p.title(m.types, m.cities))
	w.post_news("spieler", "Notartermin: Du hast %s für %s gekauft (Nebenkosten %s%s)." % [
			p.title(m.types, m.cities), Money.fmt(price), Money.fmt(int(nk["total"])),
			", Darlehen %s zu %s" % [Money.fmt(loan), Money.pct(float(off["rate"]))] if loan > 0 else ""], {"pause": true})
	return Player._ok("Gekauft: %s." % p.title(m.types, m.cities))


func list_for_sale(w: GameWorld, id: int, price: int) -> Dictionary:
	var p := find(id)
	if p == null:
		return Player._fail("Objekt nicht gefunden.")
	if price <= 0:
		return Player._fail("Bitte einen Angebotspreis angeben.")
	p.for_sale = price
	return Player._ok("Inseriert für %s (Marktwert ca. %s). Ein Käufer findet sich meist in einigen Monaten." % [
			Money.fmt(price), Money.fmt(w.real_estate.value_of(p))])


func cancel_sale(id: int) -> Dictionary:
	var p := find(id)
	if p == null or p.for_sale == 0:
		return Player._fail("Das Objekt ist nicht inseriert.")
	p.for_sale = 0
	return Player._ok("Inserat zurückgezogen.")


func sell_now(w: GameWorld, pl: Player, id: int) -> Dictionary:
	var p := find(id)
	if p == null:
		return Player._fail("Objekt nicht gefunden.")
	var price := roundi(w.real_estate.value_of(p) * QUICK_SALE)
	return _dispose(w, pl, p, price, 0, "Sofortverkauf an Investor")


## Monatliche Verkaufschance für ein inseriertes Objekt
func sale_chance(w: GameWorld, p: Property) -> float:
	var ratio := float(p.for_sale) / maxf(float(w.real_estate.value_of(p)), 1.0)
	var pr := 0.45 * exp(-12.0 * maxf(0.0, ratio - 0.97))
	var trend := w.real_estate.price_change_1y(p.city) / 100.0
	pr *= clampf(1.0 + 3.0 * trend, 0.3, 1.5)
	if p.type == "mfh":
		pr *= 0.7
	elif p.type == "gewerbe":
		pr *= 0.5
	return pr


## Vorfälligkeitsentschädigung bei Ablösung während der Zinsbindung (Cent)
func prepayment_penalty(w: GameWorld, p: Property) -> int:
	if p.loan.is_empty():
		return 0
	var today := w.calendar.day_index
	var l := p.loan
	if today - int(l["start_day"]) >= SPECULATION_DAYS or today >= int(l["bind_end"]):
		return 0  # Kündigungsrecht nach 10 Jahren (§ 489 BGB)
	var rem := float(int(l["bind_end"]) - today) / 365.25
	var diff := float(l["rate"]) - w.markets.gov_yield(rem, w.macro) - 0.3
	if diff <= 0.0:
		return Money.c(300.0)
	return roundi(int(l["balance"]) * diff / 100.0 * rem * 0.85) + Money.c(300.0)


## Steuerfrei? (10 Jahre Haltefrist oder Eigennutzung im Verkaufsjahr und den zwei Vorjahren)
func tax_free_sale(w: GameWorld, p: Property) -> bool:
	var today := w.calendar.day_index
	if today - p.purchase_day >= SPECULATION_DAYS:
		return true
	if p.self_use:
		if p.self_use_since <= p.purchase_day + 31:
			return true
		var jan := SimCalendar.days_from_date(w.calendar.year - 2, 1, 1)
		return p.self_use_since <= jan
	return false


func _dispose(w: GameWorld, pl: Player, p: Property, price: int, cost_pct: float, note: String) -> Dictionary:
	var m := w.real_estate
	var costs := roundi(price * cost_pct / 100.0)
	var vfe := prepayment_penalty(w, p)
	var payoff := 0
	if not p.loan.is_empty():
		payoff = int(p.loan["balance"]) + int(p.loan["arrears"])
	var net := price - costs - vfe - payoff
	pl.giro += net
	var gain := price - costs - vfe - (p.acq_cost - p.afa_total)
	var free := tax_free_sale(w, p)
	if not free:
		pl.private_gains_year += gain
	properties.erase(p)
	sales.append({"day": w.calendar.day_index, "title": p.title(m.types, m.cities), "price": price, "gain": gain, "free": free})
	pl._log(w, "immobilie", "", 0, 0.0, costs + vfe, 0, net, "%s: %s" % [note, p.title(m.types, m.cities)])
	var tx := "steuerfrei" if free else "steuerpflichtig (privates Veräußerungsgeschäft, unter 10 Jahren)"
	w.post_news("spieler", "%s: %s für %s verkauft. Gewinn %s, %s.%s" % [note, p.title(m.types, m.cities), Money.fmt(price),
			Money.fmt(gain), tx, " Vorfälligkeitsentschädigung %s." % Money.fmt(vfe) if vfe > Money.c(300.0) else ""], {"pause": true})
	return Player._ok("Verkauft für %s – Auszahlung nach Ablösung des Darlehens %s." % [Money.fmt(price), Money.fmt(net)])


func rent_increase(w: GameWorld, pl: Player, id: int) -> Dictionary:
	var p := find(id)
	if p == null:
		return Player._fail("Objekt nicht gefunden.")
	if p.type == "gewerbe":
		return Player._fail("Gewerbemieten sind indexiert und steigen jedes Jahr automatisch mit der Inflation.")
	if p.occupied == 0:
		return Player._fail("Das Objekt ist nicht vermietet.")
	var today := w.calendar.day_index
	if today - p.last_rent_change < RENT_STEP_DAYS:
		return Player._fail("Die letzte Mietänderung ist keine 15 Monate her (frühestens am %s)." % SimCalendar.date_str(p.last_rent_change + RENT_STEP_DAYS))
	var tight := bool(w.real_estate.city(p.city)["tight"])
	var cap := p.rent_at(today - 1095) * (1.15 if tight else 1.2)
	var target := w.real_estate.mietspiegel_m2(p)
	var nr := snappedf(minf(target, cap), 0.01)
	if nr <= p.rent_m2 + 0.05:
		return Player._fail("Keine Erhöhung möglich: Die Miete (%s €/m²) liegt bereits am Mietspiegel (%s €/m²) bzw. an der Kappungsgrenze (+%d %% in 3 Jahren)." % [
				Money.num(p.rent_m2), Money.num(target), 15 if tight else 20])
	var old := p.rent_m2
	p.rent_m2 = nr
	p.last_rent_change = today
	p.note_rent(today)
	return Player._ok("Miete von %s auf %s €/m² erhöht (+%s im Monat). Die Mieter stimmen zu." % [
			Money.num(old), Money.num(nr), Money.fmt(Money.c((nr - old) * p.unit_size() * p.occupied))])


func renovation_cost(w: GameWorld, p: Property) -> int:
	return Money.c(p.size * (300.0 + 1000.0 * (1.0 - p.condition)) * w.macro.cpi)


func renovate(w: GameWorld, pl: Player, id: int) -> Dictionary:
	var p := find(id)
	if p == null:
		return Player._fail("Objekt nicht gefunden.")
	var today := w.calendar.day_index
	if p.renovating_until > today:
		return Player._fail("Die Sanierung läuft bereits.")
	if p.condition >= 0.9:
		return Player._fail("Das Objekt ist in sehr gutem Zustand – eine Sanierung lohnt nicht.")
	var cost := renovation_cost(w, p)
	if pl.giro < cost:
		return Player._fail("Die Sanierung kostet %s – so viel liegt nicht auf deinem Girokonto." % Money.fmt(cost))
	pl.giro -= cost
	pl._month["re_costs"] = int(pl._month["re_costs"]) + cost
	p.condition = 0.95
	p.energy = maxi(0, p.energy - 2)
	p.renovating_until = today + 90
	# Modernisierungsumlage: 8 % der Kosten pro Jahr, höchstens 3 €/m² (2 € bei Mieten unter 7 €)
	var raise := 0.0
	if p.type != "gewerbe" and p.occupied > 0:
		raise = minf(0.08 * Money.eur(cost) / 12.0 / p.size, 3.0 if p.rent_m2 >= 7.0 else 2.0)
		p.rent_m2 = snappedf(p.rent_m2 + raise, 0.01)
		p.note_rent(today)
	# Steuer: anschaffungsnahe Herstellungskosten (> 15 % des Gebäudewerts in 3 Jahren) werden abgeschrieben
	var capitalized := false
	if today - p.purchase_day <= 1095:
		p.renov_window += cost
		if p.renov_window > roundi(p.building_basis * 0.15):
			capitalized = true
	if capitalized:
		p.acq_cost += cost
		p.building_basis += cost
	elif not p.self_use:
		vv["costs"] = int(vv["costs"]) + cost
	pl._log(w, "immobilie", "", 0, 0.0, 0, 0, -cost, "Sanierung %s" % p.title(w.real_estate.types, w.real_estate.cities))
	var msg := "Sanierung beauftragt (%s, Dauer 3 Monate). Zustand und Energieklasse (%s) steigen." % [Money.fmt(cost), p.energy_name()]
	if raise > 0.0:
		msg += " Modernisierungsumlage: +%s €/m²." % Money.num(raise)
	msg += " Steuerlich: " + ("anschaffungsnahe Herstellungskosten – werden über die AfA abgeschrieben." if capitalized
			else ("nicht absetzbar (Eigennutzung)." if p.self_use else "Erhaltungsaufwand – sofort als Werbungskosten absetzbar."))
	return Player._ok(msg)


func set_self_use(w: GameWorld, id: int, on: bool) -> Dictionary:
	var p := find(id)
	if p == null:
		return Player._fail("Objekt nicht gefunden.")
	if on:
		if p.self_use:
			return Player._fail("Du wohnst bereits dort.")
		if p.type != "wohnung":
			return Player._fail("Selbst einziehen kannst du nur in eine Eigentumswohnung.")
		if p.occupied > 0:
			return Player._fail("Die Wohnung ist vermietet. Erst wenn der Mieter auszieht, kannst du einziehen.")
		if self_used() != null:
			return Player._fail("Du wohnst schon in einer eigenen Wohnung.")
		p.self_use = true
		p.self_use_since = w.calendar.day_index
		return Player._ok("Du ziehst ein. Deine Miete entfällt; Hausgeld und Instandhaltung trägst du selbst.")
	if not p.self_use:
		return Player._fail("Du wohnst nicht dort.")
	p.self_use = false
	p.self_use_since = -1
	return Player._ok("Du ziehst aus und wohnst wieder zur Miete. Die Wohnung kann vermietet werden.")


func repay(w: GameWorld, pl: Player, id: int, amount: int) -> Dictionary:
	var p := find(id)
	if p == null or p.loan.is_empty():
		return Player._fail("Kein Darlehen für dieses Objekt.")
	var l := p.loan
	var today := w.calendar.day_index
	if int(l["sonder_year"]) != w.calendar.year:
		l["sonder_year"] = w.calendar.year
		l["sonder_used"] = 0
	amount = mini(amount, int(l["balance"]))
	var free_any := today - int(l["start_day"]) >= SPECULATION_DAYS
	if not free_any:
		var room := roundi(int(l["principal"]) * SONDER_PCT) - int(l["sonder_used"])
		if room <= 0:
			return Player._fail("Die kostenlose Sondertilgung (5 %% des Darlehens pro Jahr) ist für %d ausgeschöpft." % w.calendar.year)
		amount = mini(amount, room)
	if amount <= 0:
		return Player._fail("Ungültiger Betrag.")
	if pl.giro < amount:
		return Player._fail("Nicht genug Guthaben auf dem Girokonto.")
	pl.giro -= amount
	l["balance"] = int(l["balance"]) - amount
	l["sonder_used"] = int(l["sonder_used"]) + amount
	if int(l["balance"]) <= 0 and int(l["arrears"]) <= 0:
		p.loan = {}
		w.post_news("spieler", "Baudarlehen vollständig getilgt – das Objekt ist schuldenfrei.", {"pause": true})
	return Player._ok("Sondertilgung über %s gebucht." % Money.fmt(amount))


func set_rent_level(id: int, level: float) -> Dictionary:
	var p := find(id)
	if p == null:
		return Player._fail("Objekt nicht gefunden.")
	if not [0.9, 1.0, 1.1].has(snappedf(level, 0.1)):
		return Player._fail("Ungültiges Mietniveau.")
	p.rent_level = snappedf(level, 0.1)
	return Player._ok("Neuvermietungen künftig zu %d %% der Marktmiete." % roundi(p.rent_level * 100.0))


# ================================================================ Monatsablauf

func month_end(w: GameWorld, pl: Player) -> void:
	if properties.is_empty():
		return
	var m := w.real_estate
	var today := w.calendar.day_index
	var limit := -pl.dispo_limit(w)
	for p: Property in properties.duplicate():
		var t: Dictionary = m.types[p.type]
		var title := p.title(m.types, m.cities)
		if p.renovating_until > 0 and today >= p.renovating_until:
			p.renovating_until = -1
			w.post_news("spieler", "Sanierung abgeschlossen: %s." % title)
		_tenants(w, pl, p, t, title)
		if p.auto_rent and not p.self_use and p.type != "gewerbe" and p.occupied > 0 				and today - p.last_rent_change >= RENT_STEP_DAYS:
			var ri := rent_increase(w, pl, p.id)
			if ri["ok"]:
				w.post_news("spieler", "Hausverwaltung, %s: %s" % [title, ri["msg"]])
		# Mieteinnahmen und Kosten
		var rent := p.rent_month()
		var cost := running_costs(w, p)
		if pl.rng.chance(0.0035 * (1.6 - p.condition)):
			var dmg := Money.c(p.size * pl.rng.range_f(25.0, 110.0) * w.macro.cpi)
			cost += dmg
			var what: String = pl.rng.pick(["Wasserschaden", "Heizungsausfall", "Dachschaden", "Rohrbruch", "Fassadenschaden"])
			w.post_news("spieler", "%s in %s: Reparatur %s." % [what, title, Money.fmt(dmg)], {"pause": true})
		pl.giro += rent - cost
		pl._month["rent"] = int(pl._month["rent"]) + rent
		pl._month["re_costs"] = int(pl._month["re_costs"]) + cost
		if not p.self_use:
			vv["rent"] = int(vv["rent"]) + rent
			vv["costs"] = int(vv["costs"]) + cost
			var afa := mini(roundi(p.building_basis * p.afa_rate / 12.0), p.building_basis - p.afa_total)
			if afa > 0:
				p.afa_total += afa
				vv["afa"] = int(vv["afa"]) + afa
		p.condition = maxf(0.05, p.condition - 0.0004)  # mit laufender Instandhaltung nur langsame Alterung
		if not p.loan.is_empty():
			_loan_month(w, pl, p, title, limit)
		if p.for_sale > 0 and properties.has(p) and pl.rng.chance(sale_chance(w, p)):
			_dispose(w, pl, p, p.for_sale, SALE_COST_PCT, "Verkauf")


func _tenants(w: GameWorld, pl: Player, p: Property, t: Dictionary, title: String) -> void:
	var m := w.real_estate
	var today := w.calendar.day_index
	var gewerbe := p.type == "gewerbe"
	var recession := w.macro.regime == Macro.Regime.REZESSION
	# Säumige Mieter: nach Ablauf Räumung
	var still: Array[int] = []
	for mo in p.arrears:
		if mo <= 1:
			p.occupied -= 1
			var ev := Money.c((5000.0 if gewerbe else 2500.0) * w.macro.cpi)
			pl.giro -= ev
			pl._month["re_costs"] = int(pl._month["re_costs"]) + ev
			if not p.self_use:
				vv["costs"] = int(vv["costs"]) + ev
			w.post_news("spieler", "Räumung in %s abgeschlossen (Kosten %s). Die Einheit steht leer." % [title, Money.fmt(ev)], {"pause": true})
		else:
			still.append(mo - 1)
	p.arrears = still
	# Kündigungen und neue Mietausfälle
	var paying := p.paying_units()
	var leave_p := float(t["turnover"]) / 12.0
	var default_p := 0.002 + (0.004 if gewerbe and recession else 0.0)
	if p.rent_level < 0.95:
		leave_p *= 0.7
		default_p *= 0.6
	elif p.rent_level > 1.05:
		default_p *= 1.4
	for i in paying:
		if pl.rng.chance(leave_p):
			p.occupied -= 1
			if p.units == 1:
				w.post_news("spieler", "Der Mieter in %s hat gekündigt und zieht aus." % title)
		elif pl.rng.chance(default_p):
			p.arrears.append(pl.rng.range_i(3, 7))
			w.post_news("spieler", "Mietausfall in %s: Ein Mieter zahlt nicht mehr. Die Räumungsklage läuft." % title, {"pause": true})
	if p.occupied <= 0:
		p.occupied = 0
		p.rent_m2 = 0.0
	# Neuvermietung
	if not p.self_use and p.renovating_until < today:
		var vac := m.vacancy(p.city, p.type, w)
		var let_p := 0.5 * float(t["let_speed"]) * (1.0 - minf(0.8, vac * 8.0)) * exp(-6.0 * (p.rent_level - 1.0))
		for i in p.vacant_units():
			if pl.rng.chance(let_p):
				var r := snappedf(m.max_new_rent_m2(p), 0.01)
				p.rent_m2 = (p.rent_m2 * p.occupied + r) / (p.occupied + 1)
				p.occupied += 1
				p.last_rent_change = today
				p.note_rent(today)
				if p.units == 1:
					w.post_news("spieler", "Neuer Mieter für %s: %s €/m² (%s im Monat)." % [title, Money.num(r), Money.fmt(Money.c(r * p.size))])
	# Gewerbe: Indexmiete jeden Januar
	if gewerbe and w.calendar.month == 1 and p.occupied > 0:
		var h := w.macro.hist_cpi
		if h.size() > 12:
			p.rent_m2 *= h[h.size() - 1] / h[h.size() - 13]


func _loan_month(w: GameWorld, pl: Player, p: Property, title: String, limit: int) -> void:
	var l := p.loan
	var bal: int = l["balance"]
	var interest := roundi(bal * float(l["rate"]) / 1200.0)
	var pay := mini(int(l["payment"]), bal + interest)
	var due := pay + int(l["arrears"])
	if not p.self_use:
		vv["interest"] = int(vv["interest"]) + interest
	if pl.giro - due >= limit:
		pl.giro -= due
		pl._month["mortgage"] = int(pl._month["mortgage"]) + due
		l["arrears"] = 0
		l["missed"] = 0
	elif pl.giro - pay >= limit:
		pl.giro -= pay
		pl._month["mortgage"] = int(pl._month["mortgage"]) + pay
	else:
		l["arrears"] = int(l["arrears"]) + pay
		l["missed"] = int(l["missed"]) + 1
		pl.score = maxf(0.0, pl.score - 15.0)
		w.post_news("spieler", "Die Rate für das Baudarlehen (%s) konnte nicht abgebucht werden!" % Money.fmt(pay), {"pause": true})
	l["balance"] = bal + interest - pay
	if int(l["missed"]) >= 3:
		_foreclose(w, pl, p, title)
		return
	if int(l["balance"]) <= 0 and int(l["arrears"]) <= 0:
		p.loan = {}
		w.post_news("spieler", "Baudarlehen für %s vollständig getilgt." % title, {"pause": true})
		return
	if w.calendar.day_index >= int(l["bind_end"]):
		_refinance(w, pl, p, title)


## Anschlussfinanzierung zum aktuellen Zins (Zinsänderungsrisiko)
func _refinance(w: GameWorld, pl: Player, p: Property, title: String) -> void:
	var l := p.loan
	var old: float = l["rate"]
	var ltv := float(int(l["balance"])) / maxf(float(w.real_estate.value_of(p)), 1.0)
	var nr := w.real_estate.mortgage_rate(w, 10, ltv, pl.score)
	var tilg := maxf(float(l["tilgung"]), 2.0)
	l["rate"] = nr
	l["payment"] = roundi(int(l["balance"]) * (nr + tilg) / 1200.0)
	l["bind_years"] = 10
	l["bind_end"] = w.calendar.day_index + 3652
	w.post_news("spieler", "Zinsbindung für %s ausgelaufen: Anschlussfinanzierung über %s zu %s (vorher %s), neue Rate %s." % [
			title, Money.fmt(int(l["balance"])), Money.pct(nr), Money.pct(old), Money.fmt(int(l["payment"]))], {"pause": true})


## Zwangsversteigerung nach drei geplatzten Raten
func _foreclose(w: GameWorld, pl: Player, p: Property, title: String) -> void:
	var price := roundi(w.real_estate.value_of(p) * pl.rng.range_f(0.65, 0.8))
	var debt_total := int(p.loan["balance"]) + int(p.loan["arrears"])
	p.loan = {}
	var gain := price - (p.acq_cost - p.afa_total)
	if not tax_free_sale(w, p):
		pl.private_gains_year += gain
	properties.erase(p)
	pl.score = maxf(0.0, pl.score - 30.0)
	var rest := price - debt_total
	pl._log(w, "immobilie", "", 0, 0.0, 0, 0, maxi(rest, 0), "Zwangsversteigerung " + title)
	if rest >= 0:
		pl.giro += rest
		w.post_news("spieler", "Zwangsversteigerung: %s wurde für %s versteigert. Nach Ablösung des Darlehens bleiben dir %s." % [
				title, Money.fmt(price), Money.fmt(rest)], {"pause": true})
	else:
		pl.add_called_debt(w, -rest, "Restschuld Baudarlehen")
		w.post_news("spieler", "Zwangsversteigerung: %s wurde für %s versteigert. Es bleibt eine sofort fällige Restschuld von %s." % [
				title, Money.fmt(price), Money.fmt(-rest)], {"pause": true})


## Schließt das Steuerjahr: Einkünfte aus Vermietung und Verpachtung (Cent)
func close_tax_year() -> int:
	vv_last = vv.duplicate()
	vv = {"rent": 0, "interest": 0, "costs": 0, "afa": 0}
	return vv_result(vv_last)


func dispose() -> void:
	properties.clear()
