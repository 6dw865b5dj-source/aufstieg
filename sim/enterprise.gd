class_name Enterprise
extends RefCounted
## Das Einzelunternehmen des Spielers (Ebene 2): Gewerbeanmeldung, Geschäftskonto mit
## Kontokorrent, Gründerkredit, Betriebe, Umsatzsteuer (inkl. Kleinunternehmerregelung)
## und Einnahmen-Überschuss-Rechnung. Volle persönliche Haftung: Fehlbeträge über dem
## Kontokorrentrahmen werden vom privaten Girokonto ausgeglichen. Geld in Cent.

var cfg: Dictionary = {}
var registered := false
var registered_day := -1
var businesses: Array[Business] = []
var next_id := 1
var cash := 0
var loans: Array[Dictionary] = []
var monthly_draw := 0  ## Dauerauftrag Privatentnahme
var kleinunternehmer := true
var founding_year := 0
var revenue_year := 0  ## Umsatz (netto bzw. brutto als Kleinunternehmer) im laufenden Jahr
var revenue_prev := 0
var vat_due := 0  ## Umsatzsteuer − Vorsteuer im laufenden Quartal
var eur := {}  ## Einnahmen-Überschuss-Rechnung laufendes Jahr
var eur_last: Dictionary = {}
var trade_tax_last := 0
var hist_profit := PackedFloat64Array()  ## Gewinn je Monat (Euro)
var hist_cash := PackedFloat64Array()
var last_month: Dictionary = {}
var _wage0 := 1.0
var _eur_mark := 0  ## EÜR-Gewinn zum letzten Monatsabschluss


func setup(w: GameWorld) -> void:
	cfg = GameWorld._load("res://data/businesses.json")
	_wage0 = w.macro.wage_index
	_reset_eur()


func _reset_eur() -> void:
	eur = {"revenue": 0, "cogs": 0, "wages": 0, "rent": 0, "other": 0, "afa": 0, "interest": 0, "events": 0, "gains": 0}


static func eur_profit(d: Dictionary) -> int:
	return int(d.get("revenue", 0)) - int(d.get("cogs", 0)) - int(d.get("wages", 0)) - int(d.get("rent", 0)) \
			- int(d.get("other", 0)) - int(d.get("afa", 0)) - int(d.get("interest", 0)) + int(d.get("events", 0)) + int(d.get("gains", 0))


func find(id: int) -> Business:
	for b in businesses:
		if b.id == id:
			return b
	return null


func loan_balance() -> int:
	var s := 0
	for l in loans:
		s += int(l["balance"])
	return s


func equity() -> int:
	var s := cash - loan_balance()
	for b in businesses:
		s += b.equipment_book() + b.stock
	return s


func owner_hours(pl: Player) -> float:
	return float(cfg["owner_hours_employed"]) if pl.employed else float(cfg["owner_hours_full"])


func overdraft_limit() -> int:
	var n := hist_profit.size()
	if n < 3:
		return 0
	var rev := 0.0
	var k := 0
	for b in businesses:
		var h := b.hist_revenue
		for i in range(maxi(0, h.size() - 6), h.size()):
			rev += h[i]
			k += 1
	if k == 0:
		return 0
	return Money.c(rev / k * businesses.size() * 0.5)


func overdraft_rate(w: GameWorld) -> float:
	return w.macro.policy_rate + 7.0


func city_cfg(city: String) -> Dictionary:
	return cfg["cities"][city]


func min_wage(w: GameWorld) -> float:
	return Business.min_wage(w, cfg, _wage0)


# ================================================================ Businessplan

## Investitionsbedarf einer Gründung (Cent): Einrichtung, Warenbestand, Erlaubnis, Anlaufreserve
func investment(w: GameWorld, type: String, city: String) -> Dictionary:
	var t := Business.td(cfg, type)
	var cpi := w.macro.cpi
	var eq := Money.c(float(t["equipment"]) * cpi)
	var st := Money.c(float(t["stock"]) * cpi)
	var pm := Money.c((float(t["permit"]) + (float(cfg["registration_fee"]) if not registered else 0.0)) * cpi)
	var res := Money.c((float(t["rent"]) * float(city_cfg(city)["rent"]) + float(t["utilities"]) + float(cfg["other_costs"])) * cpi * 3.0)
	return {"equipment": eq, "stock": st, "permit": pm, "reserve": res, "total": eq + st + pm + res}


## Probebetrieb für den Businessplan: Personal laut Vorschlag, Marketing und Preis wie angegeben
func _plan_business(w: GameWorld, pl: Player, type: String, city: String) -> Business:
	var t := Business.td(cfg, type)
	var b := Business.new()
	b.type = type
	b.city = city
	b.marketing = float(t["marketing"])
	b.owner_works = _owner_free()
	b.assets = [{"name": "Einrichtung", "cost": Money.c(float(t["equipment"]) * w.macro.cpi), "book": Money.c(float(t["equipment"]) * w.macro.cpi),
			"monthly": Money.c(float(t["equipment"]) * w.macro.cpi / (float(t["life_years"]) * 12.0))}]
	# Erwartete Kundschaft bei eingeführtem Betrieb für den Personalvorschlag
	b.rep = 0.6
	var oh := owner_hours(pl)
	var probe := Business.new()
	probe.type = type
	probe.city = city
	probe.marketing = b.marketing
	probe.rep = 0.6
	probe.owner_works = true
	var r0 := probe.calc(w, cfg, 6, 10000.0, kleinunternehmer, _wage0)
	var plan := Business.staff_plan(cfg, t, oh if b.owner_works else 0.0, float(r0["demand"]))
	for k in plan:
		b.add_staff(cfg, k, float(t["skill_wage"]), 0.75, 0)
	b.rep = 0.25
	return b


func _owner_free() -> bool:
	for b in businesses:
		if b.owner_works:
			return false
	return true


## Prognose: Durchschnitt erstes Jahr und eingeführter Betrieb (Jahr 3), ohne Zufall
func forecast(w: GameWorld, pl: Player, type: String, city: String) -> Dictionary:
	var b := _plan_business(w, pl, type, city)
	b.comp = 0.95  # Erfahrungswert: neue Konkurrenz, Ausfälle, Personalwechsel
	var oh := owner_hours(pl)
	var y1 := {"revenue": 0, "profit": 0, "customers": 0.0}
	var y3 := {"revenue": 0, "profit": 0, "customers": 0.0}
	var ku := kleinunternehmer
	var cum := revenue_year if registered else 0
	var tx: Dictionary = cfg["tax"]
	for m in 36:
		var mo := (m % 12) + 1
		var r := b.calc(w, cfg, mo, oh, ku, _wage0)
		b.rep += 0.08 * (b.rep_target(cfg, r) - b.rep)
		b.quality = maxf(0.1, b.quality - 0.003)
		cum += int(r["revenue"])
		if ku and cum > Money.c(float(tx["small_business_prev"] if m < 12 else tx["small_business_current"])):
			ku = false
		var tgt := y1 if m < 12 else (y3 if m >= 24 else {})
		if not tgt.is_empty():
			tgt["revenue"] = int(tgt["revenue"]) + int(r["revenue"])
			tgt["profit"] = int(tgt["profit"]) + int(r["profit"])
			tgt["customers"] = float(tgt["customers"]) + float(r["served"])
	var staff_txt: Array[String] = []
	var counts := {}
	for e in b.staff:
		counts[e["kind"]] = int(counts.get(e["kind"], 0)) + 1
	for k in Business.KINDS:
		if counts.has(k):
			staff_txt.append("%d× %s" % [int(counts[k]), Business.KIND_NAMES[k]])
	return {"y1": y1, "y3": y3, "staff": b.staff.duplicate(true), "staff_text": ", ".join(staff_txt) if not staff_txt.is_empty() else "kein Personal",
			"wages": b.wage_costs(w, cfg, _wage0), "owner_works": b.owner_works, "inv": investment(w, type, city)}


func loan_rate(w: GameWorld, pl: Player) -> float:
	var lc: Dictionary = cfg["loan"]
	return snappedf(w.macro.policy_rate + float(lc["add"]) + maxf(0.0, 85.0 - pl.score) * 0.03, 0.01)


## Prüfung von Gründung und Gründerkredit (Businessplan). Bucht nichts.
func founding_offer(w: GameWorld, pl: Player, type: String, city: String, loan: int) -> Dictionary:
	if not cfg["types"].has(type) or not cfg["cities"].has(city):
		return Player._fail("Unbekannte Geschäftsidee oder Stadt.")
	var fc := forecast(w, pl, type, city)
	var inv: Dictionary = fc["inv"]
	var total: int = inv["total"]
	var lc: Dictionary = cfg["loan"]
	var own := total - loan
	var res := {"ok": false, "forecast": fc, "inv": inv, "loan": loan, "own": own, "rate": 0.0, "payment_grace": 0, "payment": 0}
	if loan < 0:
		res["msg"] = "Ungültiger Kreditbetrag."
		return res
	if own > pl.giro:
		res["msg"] = "Dir fehlen %s Eigenkapital auf dem Girokonto (benötigt %s)." % [Money.fmt(own - maxi(pl.giro, 0)), Money.fmt(own)]
		return res
	if loan == 0:
		res["ok"] = true
		res["msg"] = "Gründung aus eigenen Mitteln möglich (%s)." % Money.fmt(total)
		return res
	if loan > Money.c(float(lc["max"]) * w.macro.cpi):
		res["msg"] = "Der Gründerkredit ist auf %s begrenzt." % Money.fmt(Money.c(float(lc["max"]) * w.macro.cpi))
		return res
	if loan > roundi(total * float(lc["share"])):
		res["msg"] = "Die Förderbank finanziert höchstens %d %% des Investitionsbedarfs – mindestens %s musst du selbst einbringen." % [
				roundi(float(lc["share"]) * 100.0), Money.fmt(total - roundi(total * float(lc["share"])))]
		return res
	if pl.score < float(lc["min_score"]):
		res["msg"] = "Abgelehnt: Deine Bonität (%d) reicht nicht für einen Gründerkredit (mindestens %d)." % [roundi(pl.score), int(lc["min_score"])]
		return res
	var rate := loan_rate(w, pl)
	var months := int(lc["years"]) * 12 - int(lc["grace_months"])
	var pay := Player.annuity(loan, rate, months)
	res["rate"] = rate
	res["payment_grace"] = roundi(loan * rate / 1200.0)
	res["payment"] = pay
	var y3: Dictionary = fc["y3"]
	var profit_m := int(y3["profit"]) / 12
	if profit_m < roundi(pay * 1.2):
		res["msg"] = "Abgelehnt: Laut Businessplan reicht der erwartete Gewinn (%s im Monat ab dem 3. Jahr) nicht für die Rate von %s plus Puffer. Weniger Kredit, andere Stadt oder anderes Konzept." % [
				Money.fmt(profit_m), Money.fmt(pay)]
		return res
	res["ok"] = true
	res["msg"] = "Businessplan überzeugt: Gründerkredit %s zu %s, 2 Jahre nur Zinsen (%s), danach Rate %s." % [
			Money.fmt(loan), Money.pct(rate), Money.fmt(int(res["payment_grace"])), Money.fmt(pay)]
	return res


# ================================================================ Aktionen

func handle(w: GameWorld, pl: Player, type: String, a: Dictionary) -> Dictionary:
	if type != "biz_found" and not registered:
		return Player._fail("Du hast noch kein Gewerbe angemeldet.")
	match type:
		"biz_found":
			return found(w, pl, str(a["type"]), str(a["city"]), Money.c(float(a.get("loan", 0.0))), bool(a.get("staff", true)))
		"biz_price":
			var b := find(int(a["id"]))
			if b == null:
				return Player._fail("Betrieb nicht gefunden.")
			b.price_level = clampf(snappedf(float(a["level"]), 0.05), 0.7, 1.5)
			return Player._ok("Preisniveau auf %d %% gesetzt." % roundi(b.price_level * 100.0))
		"biz_marketing":
			var b2 := find(int(a["id"]))
			if b2 == null:
				return Player._fail("Betrieb nicht gefunden.")
			b2.marketing = clampf(roundf(float(a["amount"])), 0.0, 100000.0)
			return Player._ok("Marketingbudget: %s im Monat." % Money.fmt(Money.c(b2.marketing)))
		"biz_hire":
			return hire(w, pl, int(a["id"]), str(a["kind"]))
		"biz_fire":
			return fire(w, int(a["id"]), int(a["staff"]))
		"biz_upgrade":
			return upgrade(w, int(a["id"]))
		"biz_owner":
			return set_owner(int(a["id"]))
		"biz_auto_rehire":
			var b3 := find(int(a["id"]))
			if b3 == null:
				return Player._fail("Betrieb nicht gefunden.")
			b3.auto_rehire = bool(a["on"])
			return Player._ok("Abgänge werden %s nachbesetzt." % ("automatisch" if b3.auto_rehire else "nicht mehr automatisch"))
		"biz_sell":
			return sell(w, pl, int(a["id"]), false)
		"biz_close":
			return sell(w, pl, int(a["id"]), true)
		"biz_draw":
			return transfer(w, pl, -Money.c(float(a["amount"])))
		"biz_deposit":
			return transfer(w, pl, Money.c(float(a["amount"])))
		"biz_auto_draw":
			monthly_draw = maxi(0, Money.c(float(a["amount"])))
			return Player._ok("Dauerauftrag: monatliche Privatentnahme %s." % Money.fmt(monthly_draw) if monthly_draw > 0 else "Dauerauftrag gelöscht.")
		"biz_repay":
			return repay(w, pl, Money.c(float(a["amount"])))
	return Player._fail("Unbekannte Aktion: " + type)


func found(w: GameWorld, pl: Player, type: String, city: String, loan: int, hire_staff: bool) -> Dictionary:
	var off := founding_offer(w, pl, type, city, loan)
	if not off["ok"]:
		return off
	var inv: Dictionary = off["inv"]
	var t := Business.td(cfg, type)
	var day := w.calendar.day_index
	var first := not registered
	if first:
		registered = true
		registered_day = day
		founding_year = w.calendar.year
		kleinunternehmer = true
		revenue_year = 0
	pl.giro -= int(off["own"])
	cash += int(off["own"]) + loan
	if loan > 0:
		var lc: Dictionary = cfg["loan"]
		loans.append({"label": "Gründerkredit", "principal": loan, "balance": loan, "rate": float(off["rate"]),
				"grace": int(lc["grace_months"]), "payment": int(off["payment"]), "start_day": day})
	var b := Business.new()
	b.id = next_id
	next_id += 1
	b.type = type
	b.city = city
	b.founded_day = day
	b.marketing = float(t["marketing"])
	b.owner_works = _owner_free()
	var eq: int = inv["equipment"]
	var st: int = inv["stock"]
	cash -= eq + st + int(inv["permit"])
	if not kleinunternehmer:
		# Regelbesteuerung: Vorsteuer zurück, Anschaffung netto
		vat_due -= roundi((eq + st) * 0.19 / 1.19)
		eq = roundi(eq / 1.19)
		st = roundi(st / 1.19)
	b.assets = [{"name": "Einrichtung", "cost": eq, "book": eq, "monthly": roundi(eq / (float(t["life_years"]) * 12.0))}]
	b.stock = st
	# EÜR: Ware und Gebühren sofort als Ausgabe, Einrichtung über die AfA
	eur["cogs"] = int(eur["cogs"]) + st
	eur["other"] = int(eur["other"]) + int(inv["permit"])
	if hire_staff:
		for e in off["forecast"]["staff"]:
			_hire_into(w, pl, b, str(e["kind"]), false)
			b.target[e["kind"]] = int(b.target.get(e["kind"], 0)) + 1
	businesses.append(b)
	var name := "%s in %s" % [str(t["name"]), w.real_estate.city_name(city)]
	pl._log(w, "gewerbe", "", 0, 0.0, int(inv["permit"]), 0, -int(off["own"]), "Gründung " + name)
	if pl.gz_months == 0 and not pl.employed and pl.alg_months_left > 0:
		pl.gz_months = 6
		pl.gz_amount = pl.alg_amount + Money.c(300.0)
		pl.alg_months_left = 0
		w.post_news("spieler", "Gründungszuschuss bewilligt: 6 Monate %s (Arbeitslosengeld + 300 €)." % Money.fmt(pl.gz_amount), {"pause": true})
	w.post_news("spieler", "%s eröffnet: %s%s. Startkapital auf dem Geschäftskonto: %s." % [
			"Gewerbe angemeldet und " if first else "Weiterer Betrieb ", name,
			" (Gründerkredit %s)" % Money.fmt(loan) if loan > 0 else "", Money.fmt(cash)], {"pause": true})
	return Player._ok("Eröffnet: %s." % name)


func _hire_into(w: GameWorld, pl: Player, b: Business, kind: String, fee: bool) -> Dictionary:
	var t := b.def(cfg)
	var tight := maxf(0.0, w.macro.nairu - w.macro.unemployment)
	var factor := float(t["skill_wage"]) * (1.0 + 0.04 * tight)
	if kind == "minijob":
		factor = minf(factor, float(cfg["minijob_limit"]) / (float(cfg["hours"]["minijob"]) * float(cfg["min_wage"])))
	var lo := 0.7 if float(t["skill_wage"]) > 1.0 else 0.55
	var e := b.add_staff(cfg, kind, snappedf(factor, 0.01), snappedf(pl.rng.range_f(lo, 0.95), 0.01), w.calendar.day_index)
	if fee:
		var f := Money.c(float(cfg["recruiting"][kind]) * w.macro.cpi)
		cash -= f
		eur["other"] = int(eur["other"]) + f
	return e


func hire(w: GameWorld, pl: Player, id: int, kind: String) -> Dictionary:
	var b := find(id)
	if b == null:
		return Player._fail("Betrieb nicht gefunden.")
	if not Business.KINDS.has(kind):
		return Player._fail("Unbekannte Stellenart.")
	if b.staff.size() >= 30:
		return Player._fail("Mehr Personal passt nicht in diesen Betrieb.")
	var e := _hire_into(w, pl, b, kind, true)
	b.target[kind] = int(b.target.get(kind, 0)) + 1
	var wage := min_wage(w) * float(e["factor"])
	return Player._ok("%s eingestellt: %s €/Std., Eignung %d %%, Anzeige und Einarbeitung %s." % [Business.KIND_NAMES[kind],
			Money.num(wage), roundi(float(e["skill"]) * 100.0), Money.fmt(Money.c(float(cfg["recruiting"][kind]) * w.macro.cpi))])


func fire(w: GameWorld, id: int, staff_id: int) -> Dictionary:
	var b := find(id)
	if b == null:
		return Player._fail("Betrieb nicht gefunden.")
	for e in b.staff:
		if int(e["id"]) == staff_id:
			# Kündigungsfrist: ein Monatslohn wird noch gezahlt
			var rate := float(cfg["minijob_employer_rate"]) if str(e["kind"]) == "minijob" else float(cfg["employer_rate"])
			var c := Money.c(float(e["hours"]) * min_wage(w) * float(e["factor"]) * (1.0 + rate))
			cash -= c
			eur["wages"] = int(eur["wages"]) + c
			b.staff.erase(e)
			b.target[e["kind"]] = maxi(0, int(b.target.get(e["kind"], 0)) - 1)
			return Player._ok("Gekündigt – ein Monatslohn (%s) wird noch gezahlt." % Money.fmt(c))
	return Player._fail("Mitarbeiter nicht gefunden.")


func upgrade_cost(w: GameWorld, b: Business) -> int:
	return Money.c(float(b.def(cfg)["equipment"]) * 0.5 * w.macro.cpi)


func upgrade(w: GameWorld, id: int) -> Dictionary:
	var b := find(id)
	if b == null:
		return Player._fail("Betrieb nicht gefunden.")
	if b.quality >= 0.95:
		return Player._fail("Die Ausstattung ist auf dem neuesten Stand.")
	var c := upgrade_cost(w, b)
	if cash - c < -overdraft_limit():
		return Player._fail("Modernisierung kostet %s – nicht genug auf dem Geschäftskonto (inkl. Kontokorrent)." % Money.fmt(c))
	cash -= c
	if not kleinunternehmer:
		vat_due -= roundi(c * 0.19 / 1.19)
		c = roundi(c / 1.19)
	b.assets.append({"name": "Modernisierung", "cost": c, "book": c, "monthly": roundi(c / (float(b.def(cfg)["life_years"]) * 12.0))})
	b.quality = minf(1.0, b.quality + 0.25)
	return Player._ok("Modernisiert für %s: Ausstattung jetzt %d %%. Wird über die Nutzungsdauer abgeschrieben." % [Money.fmt(c), roundi(b.quality * 100.0)])


## Offene Sollstellen nachbesetzen (Anzeige und Einarbeitung kosten Geld)
func _rehire(w: GameWorld, pl: Player, b: Business, label: String) -> void:
	var have := {}
	for e in b.staff:
		have[e["kind"]] = int(have.get(e["kind"], 0)) + 1
	var n := 0
	for k in b.target.keys():
		for i in int(b.target[k]) - int(have.get(k, 0)):
			_hire_into(w, pl, b, str(k), true)
			n += 1
	if n > 0:
		w.post_news("spieler", "%s: %d offene Stelle%s nachbesetzt." % [label, n, "" if n == 1 else "n"])


func set_owner(id: int) -> Dictionary:
	var b := find(id)
	if b == null:
		return Player._fail("Betrieb nicht gefunden.")
	for x in businesses:
		x.owner_works = x == b
	return Player._ok("Du arbeitest jetzt selbst in diesem Betrieb mit.")


## Kaufpreis bei Verkauf: Ertragswert (3 × Gewinn nach Unternehmerlohn) plus Substanz
func sale_value(w: GameWorld, pl: Player, b: Business) -> int:
	var p12 := b.profit_12m() * 12.0 / maxf(1.0, minf(12.0, float(b.hist_profit.size())))
	var owner_wage := owner_hours(pl) * min_wage(w) * 1.3 * 12.0 if b.owner_works else 0.0
	var earn := maxf(0.0, p12 - owner_wage) * 3.0
	return Money.c(earn) + roundi(b.equipment_book() * 0.7) + b.stock


func sell(w: GameWorld, pl: Player, id: int, close: bool) -> Dictionary:
	var b := find(id)
	if b == null:
		return Player._fail("Betrieb nicht gefunden.")
	var book := b.equipment_book() + b.stock
	var price := 0
	var label := b.title(cfg, w.real_estate.city_name(b.city))
	if close:
		price = roundi(b.equipment_book() * 0.25) + roundi(b.stock * 0.5)
		var sev := b.wage_costs(w, cfg, _wage0)
		cash -= sev
		eur["wages"] = int(eur["wages"]) + sev
	else:
		if b.months < 6:
			return Player._fail("Ein Betrieb unter 6 Monaten findet keinen Käufer – nur Schließen ist möglich.")
		price = sale_value(w, pl, b)
	cash += price
	eur["gains"] = int(eur["gains"]) + price - book
	businesses.erase(b)
	if not businesses.is_empty() and b.owner_works:
		businesses[0].owner_works = true
	pl._log(w, "gewerbe", "", 0, 0.0, 0, 0, price, ("Schließung " if close else "Verkauf ") + label)
	var msg := ("%s geschlossen: Einrichtung und Ware für %s verwertet, Personal mit einem Monatslohn abgefunden." if close
			else "%s verkauft für %s (Personal wird übernommen).") % [label, Money.fmt(price)]
	w.post_news("spieler", msg + " Ergebnis gegenüber Buchwert: %s." % Money.fmt(price - book), {"pause": true})
	return Player._ok(msg)


func transfer(w: GameWorld, pl: Player, amount: int) -> Dictionary:
	if amount > 0:
		if pl.giro < amount:
			return Player._fail("Nicht genug Guthaben auf dem Girokonto.")
		pl.giro -= amount
		cash += amount
		return Player._ok("Einlage %s aufs Geschäftskonto." % Money.fmt(amount))
	if amount < 0:
		if cash + amount < 0:
			return Player._fail("So viel liegt nicht auf dem Geschäftskonto (Guthaben %s)." % Money.fmt(maxi(cash, 0)))
		cash += amount
		pl.giro -= amount
		return Player._ok("Privatentnahme %s aufs Girokonto." % Money.fmt(-amount))
	return Player._fail("Betrag ist 0.")


func repay(w: GameWorld, pl: Player, amount: int) -> Dictionary:
	if loans.is_empty():
		return Player._fail("Kein Gründerkredit offen.")
	var l: Dictionary = loans[0]
	amount = mini(amount, int(l["balance"]))
	if amount <= 0 or cash < amount:
		return Player._fail("Nicht genug Guthaben auf dem Geschäftskonto.")
	cash -= amount
	l["balance"] = int(l["balance"]) - amount
	if int(l["balance"]) <= 0:
		loans.erase(l)
		return Player._ok("Gründerkredit vollständig getilgt (Förderkredite: Sondertilgung kostenlos).")
	var rest := int(l["grace"]) > 0
	if not rest:
		var q := 1.0 + float(l["rate"]) / 1200.0
		var n := 1
		var pay := float(int(l["payment"]))
		var bal := float(int(l["balance"]))
		if pay > bal * (q - 1.0):
			n = ceili(-log(1.0 - bal * (q - 1.0) / pay) / log(q))
		l["payment"] = Player.annuity(int(l["balance"]), float(l["rate"]), maxi(1, n))
	return Player._ok("Sondertilgung %s gebucht." % Money.fmt(amount))


# ================================================================ Monatsablauf

func month_end(w: GameWorld, pl: Player, month: int) -> void:
	if not registered:
		return
	var oh := owner_hours(pl)
	var tot := {"revenue": 0, "profit": 0, "wages": 0}
	for b in businesses:
		var label := b.title(cfg, w.real_estate.city_name(b.city))
		var r := b.simulate(w, cfg, month, oh, kleinunternehmer, _wage0, pl.rng, label)
		if b.auto_rehire:
			_rehire(w, pl, b, label)
		var cash_in := int(r["gross"]) + maxi(0, int(r["events"]))
		var cash_out := int(r["cogs"]) + int(r["rent"]) + int(r["other"]) + int(r["vat_in"]) + int(r["wages"]) + maxi(0, -int(r["events"]))
		cash += cash_in - cash_out
		vat_due += int(r["vat_out"]) - int(r["vat_in"])
		revenue_year += int(r["revenue"])
		for k in ["revenue", "cogs", "wages", "rent", "other", "afa", "events"]:
			eur[k] = int(eur[k]) + int(r[k])
		tot["revenue"] = int(tot["revenue"]) + int(r["revenue"])
		tot["profit"] = int(tot["profit"]) + int(r["profit"])
		tot["wages"] = int(tot["wages"]) + int(r["wages"])
	# Kredite
	var interest := 0
	for l in loans.duplicate():
		var i := roundi(int(l["balance"]) * float(l["rate"]) / 1200.0)
		interest += i
		var pay := i
		if int(l["grace"]) > 0:
			l["grace"] = int(l["grace"]) - 1
		else:
			pay = mini(int(l["payment"]), int(l["balance"]) + i)
		cash -= pay
		l["balance"] = int(l["balance"]) + i - pay
		if int(l["balance"]) <= 0:
			loans.erase(l)
			w.post_news("spieler", "Gründerkredit vollständig zurückgezahlt.", {"pause": true})
	if cash < 0:
		var oi := roundi(-cash * overdraft_rate(w) / 1200.0)
		interest += oi
		cash -= oi
	eur["interest"] = int(eur["interest"]) + interest
	# Monatsgewinn exakt aus der EÜR (inkl. Einstellungs- und Kündigungskosten seit dem letzten Abschluss)
	tot["profit"] = eur_profit(eur) - _eur_mark
	_eur_mark = eur_profit(eur)
	# Umsatzsteuer-Voranmeldung je Quartal
	if month % 3 == 0 and vat_due != 0:
		cash -= vat_due
		if vat_due > 0:
			w.post_news("spieler", "Umsatzsteuer-Voranmeldung Q%d: %s ans Finanzamt." % [month / 3, Money.fmt(vat_due)])
		else:
			w.post_news("spieler", "Umsatzsteuer-Voranmeldung Q%d: %s Vorsteuer-Erstattung." % [month / 3, Money.fmt(-vat_due)])
		vat_due = 0
	# Kleinunternehmergrenze im laufenden Jahr
	var tx: Dictionary = cfg["tax"]
	var lim := float(tx["small_business_prev"]) if w.calendar.year == founding_year else float(tx["small_business_current"])
	if kleinunternehmer and revenue_year > Money.c(lim):
		kleinunternehmer = false
		w.post_news("spieler", "Dein Umsatz hat %s überschritten: Ab sofort musst du Umsatzsteuer ausweisen (keine Kleinunternehmerregelung mehr), darfst dafür aber Vorsteuer abziehen." % Money.fmt(Money.c(lim)), {"pause": true})
	# Privatentnahme per Dauerauftrag
	if monthly_draw > 0:
		var d := mini(monthly_draw, maxi(0, cash))
		if d > 0:
			cash -= d
			pl.giro += d
			pl._month["draw"] = int(pl._month["draw"]) + d
		if d < monthly_draw:
			w.post_news("spieler", "Die monatliche Privatentnahme konnte nur teilweise ausgeführt werden (%s von %s)." % [Money.fmt(d), Money.fmt(monthly_draw)])
	# Persönliche Haftung: Fehlbetrag über dem Kontokorrent gleicht das Privatkonto aus
	var lim2 := overdraft_limit()
	if cash < -lim2:
		var need := -lim2 - cash
		pl.giro -= need
		cash += need
		pl._month["draw"] = int(pl._month["draw"]) - need
		w.post_news("spieler", "Geschäftskonto über dem Kontokorrentrahmen: %s wurden von deinem Girokonto ausgeglichen (persönliche Haftung)." % Money.fmt(need), {"pause": true})
	hist_profit.append(Money.eur(int(tot["profit"])))
	hist_cash.append(Money.eur(cash))
	last_month = tot


## Jahresabschluss: EÜR-Gewinn, Gewerbesteuer (wird vom Geschäftskonto gezahlt). Gibt Kennzahlen zurück.
func close_year(w: GameWorld) -> Dictionary:
	if not registered:
		return {}
	var tx: Dictionary = cfg["tax"]
	var profit := eur_profit(eur)
	# Hebesatz: Zerlegung nach Umsatz der Betriebe
	var hs := 0.0
	var rev := 0.0
	for b in businesses:
		var r12 := b.revenue_12m()
		hs += float(city_cfg(b.city)["hebesatz"]) * r12
		rev += r12
	var hebesatz := hs / rev if rev > 0.0 else 400.0
	var ertrag := floorf(maxf(0.0, Money.eur(profit) - float(tx["trade_tax_allowance"])) / 100.0) * 100.0
	var mess := ertrag * float(tx["trade_tax_index"])
	var gewst := Money.c(mess * hebesatz / 100.0)
	if gewst > 0:
		cash -= gewst
		w.post_news("spieler", "Gewerbesteuerbescheid %d: Gewinn %s, Hebesatz %d %% → %s Gewerbesteuer." % [
				w.calendar.year - 1, Money.fmt(profit), roundi(hebesatz), Money.fmt(gewst)], {"pause": true})
	trade_tax_last = gewst
	eur_last = eur.duplicate()
	eur_last["profit"] = profit
	eur_last["gewst"] = gewst
	eur_last["mess"] = Money.c(mess)
	revenue_prev = revenue_year
	revenue_year = 0
	var was := kleinunternehmer
	kleinunternehmer = revenue_prev <= Money.c(float(tx["small_business_prev"]))
	if was and not kleinunternehmer:
		pass
	elif not was and kleinunternehmer:
		w.post_news("spieler", "Dein Vorjahresumsatz lag unter %s – du bist wieder Kleinunternehmer (keine Umsatzsteuer)." % Money.fmt(Money.c(float(tx["small_business_prev"]))))
	_reset_eur()
	_eur_mark = 0
	return {"profit": profit, "gewst": gewst, "mess": Money.c(mess)}


## Krankenversicherung für Selbstständige ohne Job (Cent je Monat)
func health_insurance(w: GameWorld) -> int:
	var tx: Dictionary = cfg["tax"]
	var p := 0.0
	var n := hist_profit.size()
	for i in range(maxi(0, n - 12), n):
		p += hist_profit[i]
	var base := p / maxf(1.0, minf(12.0, float(n)))
	base = clampf(base, float(tx["kv_min_base"]) * w.macro.cpi, float(tx["kv_max_base"]) * w.macro.cpi)
	return Money.c(base * float(tx["kv_rate"]))


func dispose() -> void:
	businesses.clear()
