class_name Player
extends RefCounted
## Die Spielfigur auf Ebene 1 (Privatperson): Job, Girokonto mit Dispo, Tagesgeld,
## Konsumkredite mit Bonität, Wertpapierdepot mit Orders und Abgeltungssteuer.
## Alle Geldbeträge in Cent (int). Änderungen laufen über handle_action(), damit
## Spielstände durch Wiederholen der Aktionen exakt rekonstruiert werden können.

const MAX_TRANSACTIONS := 300

var name := "Spieler"
var birth_year := 2005
var job_title := ""
var employed := true
var gross_base := 0.0  ## Monatsbrutto in Euro beim Lohnindex wage_ref
var wage_ref := 1.0
var fixed_base := 0.0  ## Fixkosten in Euro beim Preisindex cpi_ref
var cpi_ref := 1.0
var alg_months_left := 0
var alg_amount := 0  ## Arbeitslosengeld je Monat (Cent)
var basic_income := 563.0
var benefit_share := 0.6
var benefit_months := 12

var giro := 0
var tagesgeld := 0
var dispo_factor := 1.0
var score := 85.0
var broker_id := "neo"
var loans: Array[Dictionary] = []
var positions: Dictionary = {}  ## Ticker -> Array[Dictionary] Lose {"shares", "cost", "day"}
var orders: Array[Dictionary] = []
var next_order_id := 1
var next_loan_id := 1

# Steuern (Cent)
var freistellung := 0
var allowance_used := 0
var pot_stocks := 0  ## Aktienverlusttopf
var pot_other := 0  ## allgemeiner Verlusttopf
var tax_year := 0
var tax_total := 0
var realized_year := 0
var dividends_year := 0
var interest_year := 0
var fees_total := 0

var distress_months := 0
var insolvent := false
var networth_hist := PackedFloat64Array()  ## Euro, monatlich
var transactions: Array[Dictionary] = []
var last_month: Dictionary = {}  ## Einnahmen/Ausgaben des letzten Monats (Cent)
var _month: Dictionary = {}
var rng: SimRng
var brokers: Dictionary = {}
var life_events: Array = []


func setup(w: GameWorld, start: Dictionary, p_name: String, seed_value: int) -> void:
	rng = SimRng.new(seed_value * 7919 + 13)
	name = p_name
	birth_year = w.calendar.year - int(start["age"])
	job_title = start["job_title"]
	gross_base = start["gross_month"]
	wage_ref = w.macro.wage_index
	fixed_base = start["fixed_costs_month"]
	cpi_ref = w.macro.cpi
	score = start["score"]
	broker_id = start["broker"]
	dispo_factor = start["dispo_factor"]
	benefit_share = start["unemployment_benefit_share"]
	benefit_months = int(start["unemployment_benefit_months"])
	basic_income = start["basic_income_month"]
	var bd: Dictionary = GameWorld._load("res://data/brokers.json")
	brokers = bd["brokers"]
	var ed: Dictionary = GameWorld._load("res://data/life_events.json")
	life_events = ed["events"]
	_reset_month()
	var sl: Dictionary = start["start_loan"]
	_open_loan(w, Money.c(float(sl["amount"])), float(sl["rate"]), int(sl["months"]), "Startkredit")
	_log(w, "kredit", "", 0, 0.0, 0, 0, Money.c(float(sl["amount"])), "Startkredit ausgezahlt")


# ================================================================ Kennzahlen

func age(w: GameWorld) -> int:
	return w.calendar.year - birth_year


func gross_month(w: GameWorld) -> float:
	return gross_base * w.macro.wage_index / wage_ref


func salary(w: GameWorld) -> Dictionary:
	return w.country.net_salary(gross_month(w))


func net_income_month(w: GameWorld) -> int:
	if employed:
		return Money.c(float(salary(w)["net"]))
	if alg_months_left > 0:
		return alg_amount
	return Money.c(basic_income * w.macro.cpi / cpi_ref)


func fixed_costs(w: GameWorld) -> int:
	return Money.c(fixed_base * w.macro.cpi / cpi_ref)


func dispo_limit(w: GameWorld) -> int:
	if not employed or _has_called_loan():
		return 0
	return roundi(net_income_month(w) * dispo_factor)


func loan_payments() -> int:
	var s := 0
	for l in loans:
		if str(l["status"]) == "laufend":
			s += int(l["payment"])
	return s


func loan_balance() -> int:
	var s := 0
	for l in loans:
		s += int(l["balance"]) + int(l["arrears"])
	return s


func shares_held(ticker: String) -> int:
	var n := 0
	if positions.has(ticker):
		for lot in positions[ticker]:
			n += int(lot["shares"])
	return n


func cost_basis(ticker: String) -> int:
	var c := 0
	if positions.has(ticker):
		for lot in positions[ticker]:
			c += int(lot["cost"])
	return c


func position_value(w: GameWorld, ticker: String) -> int:
	var s: Stock = w.exchange.by_ticker.get(ticker)
	if s == null:
		return 0
	return Money.c(shares_held(ticker) * s.price)


func depot_value(w: GameWorld) -> int:
	var v := 0
	for t in positions.keys():
		v += position_value(w, t)
	return v


func net_worth(w: GameWorld) -> int:
	return giro + tagesgeld + depot_value(w) - loan_balance()


func tagesgeld_rate(w: GameWorld) -> float:
	return maxf(0.0, w.macro.policy_rate - float(w.country.banking["tagesgeld_discount"]))


func dispo_rate(w: GameWorld) -> float:
	return w.macro.policy_rate + float(w.country.banking["dispo_rate_add"])


func broker() -> Dictionary:
	return brokers[broker_id]


func order_fee(value_eur: float) -> int:
	var b := broker()
	var fee := float(b["fee_fixed"]) + float(b["fee_pct"]) * value_eur
	fee = clampf(fee, float(b["fee_min"]), float(b["fee_max"]))
	return Money.c(fee)


func _has_called_loan() -> bool:
	for l in loans:
		if str(l["status"]) == "gekündigt":
			return true
	return false


# ================================================================ Aktionen (für Wiederholung)

func handle_action(w: GameWorld, type: String, p: Dictionary) -> Dictionary:
	if insolvent:
		return _fail("Privatinsolvenz – keine Aktionen mehr möglich.")
	match type:
		"order":
			return place_order(w, str(p["ticker"]), str(p["side"]), int(p["shares"]), str(p["kind"]),
					float(p.get("limit", 0.0)), str(p.get("validity", "tag")))
		"cancel_order":
			return cancel_order(w, int(p["id"]))
		"loan":
			return apply_loan(w, Money.c(float(p["amount"])), int(p["months"]))
		"repay":
			return special_repayment(w, int(p["id"]), Money.c(float(p["amount"])))
		"tagesgeld":
			return transfer_tagesgeld(w, Money.c(float(p["amount"])))
		"freistellung":
			return set_freistellung(w, Money.c(float(p["amount"])))
		"broker":
			return set_broker(w, str(p["id"]))
		"quit_job":
			return quit_job(w)
	return _fail("Unbekannte Aktion: " + type)


static func _ok(msg: String, extra: Dictionary = {}) -> Dictionary:
	var d := {"ok": true, "msg": msg}
	d.merge(extra)
	return d


static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "msg": msg}


# ================================================================ Monatsablauf

func _reset_month() -> void:
	_month = {"income": 0, "fixed": 0, "loans": 0, "interest": 0, "events": 0, "tax": 0}


func month_end(w: GameWorld) -> void:
	if insolvent:
		return
	# Einkommen
	var inc := net_income_month(w)
	giro += inc
	_month["income"] = int(_month["income"]) + inc
	if not employed and alg_months_left > 0:
		alg_months_left -= 1
		if alg_months_left == 0:
			w.post_news("spieler", "Dein Arbeitslosengeld läuft aus. Du erhältst nun Grundsicherung.", {"pause": true})
	# Fixkosten
	var fc := fixed_costs(w)
	giro -= fc
	_month["fixed"] = int(_month["fixed"]) + fc
	# Zinsen
	if tagesgeld > 0:
		var ti := roundi(tagesgeld * tagesgeld_rate(w) / 1200.0)
		if ti > 0:
			var tax := _tax_on_income(w, ti)
			tagesgeld += ti - tax
			interest_year += ti
			_month["interest"] = int(_month["interest"]) + ti
			_month["tax"] = int(_month["tax"]) + tax
	if giro < 0:
		var di := roundi(-giro * dispo_rate(w) / 1200.0)
		giro -= di
		_month["interest"] = int(_month["interest"]) - di
	_loans_month(w)
	_life_events(w)
	_job_market(w)
	_check_solvency(w)
	_update_score(w)
	networth_hist.append(Money.eur(net_worth(w)))
	last_month = _month
	_reset_month()


func year_end(w: GameWorld) -> void:
	if insolvent:
		return
	w.post_news("spieler", "Jahressteuerbescheinigung %d: Kursgewinne %s, Dividenden %s, Zinsen %s, Steuer gezahlt %s." % [
		w.calendar.year - 1, Money.fmt(realized_year), Money.fmt(dividends_year),
		Money.fmt(interest_year), Money.fmt(tax_year)])
	allowance_used = 0
	tax_year = 0
	realized_year = 0
	dividends_year = 0
	interest_year = 0


# ================================================================ Kredite

## Annuität je Monat (Cent)
static func annuity(principal: int, rate_pa: float, months: int) -> int:
	var q := 1.0 + rate_pa / 1200.0
	if absf(rate_pa) < 1e-9:
		return roundi(float(principal) / months)
	return roundi(principal * pow(q, months) * (q - 1.0) / (pow(q, months) - 1.0))


func loan_rate_for(w: GameWorld) -> float:
	var b := w.country.banking
	return snappedf(w.macro.policy_rate + float(b["consumer_base_add"])
			+ (100.0 - score) * float(b["consumer_risk_per_point"]), 0.01)


## Prüft einen Kreditantrag (Bonität und Haushaltsrechnung). Bucht nichts.
func loan_offer(w: GameWorld, amount: int, months: int) -> Dictionary:
	if amount < Money.c(500.0) or amount > Money.c(75000.0):
		return _fail("Kreditbetrag muss zwischen 500 € und 75.000 € liegen.")
	if months < 12 or months > 84:
		return _fail("Laufzeit muss zwischen 12 und 84 Monaten liegen.")
	var rate := loan_rate_for(w)
	var payment := annuity(amount, rate, months)
	var res := {"ok": false, "rate": rate, "payment": payment, "amount": amount, "months": months,
			"total": payment * months}
	if score < 60.0:
		res["msg"] = "Abgelehnt: Deine Bonität (%.0f) reicht nicht aus. Mindestens 60 nötig." % score
		return res
	if _has_called_loan():
		res["msg"] = "Abgelehnt: Ein gekündigter Kredit ist noch offen."
		return res
	var free := net_income_month(w) - fixed_costs(w) - loan_payments()
	var max_service := roundi(net_income_month(w) * float(w.country.banking["max_debt_service_ratio"]))
	if not employed:
		res["msg"] = "Abgelehnt: Ohne regelmäßiges Einkommen vergibt die Bank keinen Kredit."
		return res
	if payment > free or loan_payments() + payment > max_service:
		res["msg"] = "Abgelehnt: Die Rate von %s übersteigt deinen finanziellen Spielraum (frei: %s)." % [
				Money.fmt(payment), Money.fmt(maxi(free, 0))]
		return res
	res["ok"] = true
	res["msg"] = "Angebot: %s zu %s eff., %d Monate, Rate %s." % [
			Money.fmt(amount), Money.pct(rate), months, Money.fmt(payment)]
	return res


func apply_loan(w: GameWorld, amount: int, months: int) -> Dictionary:
	var off := loan_offer(w, amount, months)
	if not off["ok"]:
		return off
	_open_loan(w, amount, float(off["rate"]), months, "Ratenkredit")
	score = maxf(0.0, score - 2.0)  # neue Anfrage/Kredit belastet kurzfristig
	_log(w, "kredit", "", 0, 0.0, 0, 0, amount, "Kredit ausgezahlt")
	w.post_news("spieler", "Kredit über %s ausgezahlt (%s, Rate %s)." % [
			Money.fmt(amount), Money.pct(float(off["rate"])), Money.fmt(int(off["payment"]))])
	return _ok(str(off["msg"]))


func _open_loan(w: GameWorld, amount: int, rate: float, months: int, label: String) -> void:
	loans.append({
		"id": next_loan_id, "label": label, "principal": amount, "balance": amount,
		"rate": rate, "months": months, "months_left": months,
		"payment": annuity(amount, rate, months), "arrears": 0, "missed": 0,
		"status": "laufend", "start_day": w.calendar.day_index, "called_months": 0,
	})
	next_loan_id += 1
	giro += amount


func _loans_month(w: GameWorld) -> void:
	var limit := -dispo_limit(w)
	var fee := Money.c(float(w.country.banking["dunning_fee_eur"]))
	var done: Array[Dictionary] = []
	for l in loans:
		var bal: int = l["balance"]
		var rate: float = l["rate"]
		if str(l["status"]) == "gekündigt":
			# Verzugszins und Einzug des fälligen Gesamtbetrags
			var due := bal + int(l["arrears"])
			due += roundi(due * (w.macro.policy_rate + 5.0) / 1200.0)
			var pay := clampi(giro - limit, 0, due)
			giro -= pay
			_month["loans"] = int(_month["loans"]) + pay
			l["balance"] = due - pay
			l["arrears"] = 0
			l["called_months"] = int(l["called_months"]) + 1
			if int(l["balance"]) <= 0:
				done.append(l)
				w.post_news("spieler", "Der gekündigte Kredit ist vollständig beglichen.")
			continue
		var interest := roundi(bal * rate / 1200.0)
		var payment := mini(int(l["payment"]), bal + interest)
		var due_total := payment + int(l["arrears"])
		if giro - due_total >= limit:
			giro -= due_total
			_month["loans"] = int(_month["loans"]) + due_total
			l["balance"] = bal + interest - payment
			l["arrears"] = 0
			l["missed"] = 0
		elif giro - payment >= limit:
			giro -= payment
			_month["loans"] = int(_month["loans"]) + payment
			l["balance"] = bal + interest - payment
		else:
			# Rate geplatzt: Rückstand, Mahngebühr, Bonität
			l["balance"] = bal + interest - payment
			l["arrears"] = int(l["arrears"]) + payment + fee
			l["missed"] = int(l["missed"]) + 1
			score = maxf(0.0, score - 12.0)
			w.post_news("spieler", "Kreditrate über %s konnte nicht abgebucht werden! Mahnung mit %s Gebühr." % [
					Money.fmt(payment), Money.fmt(fee)], {"pause": true})
			if int(l["missed"]) >= 2:
				l["status"] = "gekündigt"
				score = maxf(0.0, score - 25.0)
				w.post_news("spieler", "Die Bank kündigt deinen Kredit nach zwei geplatzten Raten. Die Restschuld von %s ist sofort fällig." % \
						Money.fmt(int(l["balance"]) + int(l["arrears"])), {"pause": true})
		l["months_left"] = maxi(0, int(l["months_left"]) - 1)
		if int(l["balance"]) <= 0 and int(l["arrears"]) <= 0:
			done.append(l)
			score = minf(100.0, score + 3.0)
			w.post_news("spieler", "%s vollständig zurückgezahlt." % str(l["label"]), {"pause": true})
	for l in done:
		loans.erase(l)


## Sondertilgung mit Vorfälligkeitsentschädigung (1 %, bei Restlaufzeit ≤ 12 Monate 0,5 %)
func special_repayment(w: GameWorld, loan_id: int, amount: int) -> Dictionary:
	for l in loans:
		if int(l["id"]) != loan_id:
			continue
		if str(l["status"]) != "laufend":
			return _fail("Dieser Kredit wurde gekündigt – Zahlungen werden automatisch eingezogen.")
		var bal: int = l["balance"]
		amount = mini(amount, bal)
		if amount <= 0:
			return _fail("Ungültiger Betrag.")
		var b := w.country.banking
		var fee_rate: float = b["early_repayment_fee"] if int(l["months_left"]) > 12 else b["early_repayment_fee_short"]
		var fee := roundi(amount * fee_rate)
		if giro < amount + fee:
			return _fail("Nicht genug Guthaben auf dem Girokonto (benötigt %s inkl. %s Vorfälligkeitsentschädigung)." % [
					Money.fmt(amount + fee), Money.fmt(fee)])
		giro -= amount + fee
		l["balance"] = bal - amount
		if int(l["balance"]) <= 0:
			loans.erase(l)
			score = minf(100.0, score + 3.0)
			w.post_news("spieler", "%s vorzeitig vollständig getilgt." % str(l["label"]))
		else:
			# Rate bleibt, Laufzeit verkürzt sich
			var q := 1.0 + float(l["rate"]) / 1200.0
			var pay := float(int(l["payment"]))
			var rest := float(int(l["balance"]))
			var n := 1
			if pay > rest * (q - 1.0):
				n = ceili(-log(1.0 - rest * (q - 1.0) / pay) / log(q))
			l["months_left"] = maxi(1, n)
		_log(w, "tilgung", "", 0, 0.0, fee, 0, -(amount + fee), "Sondertilgung")
		return _ok("Sondertilgung über %s gebucht (Entschädigung %s)." % [Money.fmt(amount), Money.fmt(fee)])
	return _fail("Kredit nicht gefunden.")


# ================================================================ Konten, Job

func transfer_tagesgeld(w: GameWorld, amount: int) -> Dictionary:
	if amount > 0:
		if giro < amount:
			return _fail("Nicht genug Guthaben auf dem Girokonto.")
		giro -= amount
		tagesgeld += amount
		return _ok("%s aufs Tagesgeld überwiesen." % Money.fmt(amount))
	elif amount < 0:
		if tagesgeld < -amount:
			return _fail("So viel liegt nicht auf dem Tagesgeld.")
		tagesgeld += amount
		giro -= amount
		return _ok("%s vom Tagesgeld aufs Girokonto überwiesen." % Money.fmt(-amount))
	return _fail("Betrag ist 0.")


func set_freistellung(w: GameWorld, amount: int) -> Dictionary:
	var max_a := Money.c(w.country.saver_allowance_eur)
	freistellung = clampi(amount, 0, max_a)
	return _ok("Freistellungsauftrag über %s erteilt." % Money.fmt(freistellung))


func set_broker(w: GameWorld, id: String) -> Dictionary:
	if not brokers.has(id):
		return _fail("Unbekannter Broker.")
	if id == broker_id:
		return _fail("Du bist bereits bei diesem Broker.")
	broker_id = id
	var b := broker()
	return _ok("Depot zum %s übertragen (kostenlos)." % str(b["name"]))


func quit_job(w: GameWorld) -> Dictionary:
	if not employed:
		return _fail("Du bist bereits ohne Job.")
	employed = false
	alg_months_left = 0  # Eigenkündigung: Sperrzeit, vereinfacht kein Arbeitslosengeld
	w.post_news("spieler", "Du hast gekündigt. Ab jetzt lebst du von deinem Vermögen (Grundsicherung erst bei Bedürftigkeit).",
			{"pause": true})
	return _ok("Job gekündigt.")


func _job_market(w: GameWorld) -> void:
	if employed:
		return
	# Jobsuche: in Rezessionen schwerer
	var p := 0.18 if w.macro.regime != Macro.Regime.REZESSION else 0.08
	if alg_months_left == 0 and Money.eur(giro + tagesgeld) > 20000.0:
		return  # Wer freiwillig vom Vermögen lebt, sucht nicht aktiv
	if rng.chance(p):
		employed = true
		gross_base *= rng.range_f(0.92, 1.05)
		w.post_news("spieler", "Du hast einen neuen Job gefunden (brutto %s im Monat)." % \
				Money.fmt(Money.c(gross_month(w))), {"pause": true})


func _life_events(w: GameWorld) -> void:
	for e in life_events:
		var ev: Dictionary = e
		var p: float = ev["prob"]
		var kind := str(ev["type"])
		if kind == "jobloss":
			if not employed:
				continue
			if w.macro.regime == Macro.Regime.REZESSION:
				p = ev["recession_prob"]
		if not rng.chance(p):
			continue
		var text := str(ev["text"])
		var infl := w.macro.cpi / cpi_ref
		match kind:
			"cost":
				var c := Money.c(rng.range_f(float(ev["min"]), float(ev["max"])) * infl)
				giro -= c
				_month["events"] = int(_month["events"]) - c
				w.post_news("spieler", text % Money.fmt(c), {"pause": true})
			"gift":
				var g := Money.c(rng.range_f(float(ev["min"]), float(ev["max"])) * infl)
				giro += g
				_month["events"] = int(_month["events"]) + g
				w.post_news("spieler", text % Money.fmt(g), {"pause": true})
			"bonus":
				if not employed:
					continue
				var bo := roundi(net_income_month(w) * rng.range_f(float(ev["min"]), float(ev["max"])))
				giro += bo
				_month["events"] = int(_month["events"]) + bo
				w.post_news("spieler", text % Money.fmt(bo))
			"raise":
				if not employed:
					continue
				var r := rng.range_f(float(ev["min"]), float(ev["max"]))
				gross_base *= 1.0 + r
				w.post_news("spieler", text % ("%.1f %%" % (r * 100.0)).replace(".", ","))
			"jobloss":
				employed = false
				alg_months_left = benefit_months
				alg_amount = roundi(Money.c(float(salary(w)["net"])) * benefit_share)
				w.post_news("spieler", text + " Arbeitslosengeld: %s im Monat für %d Monate." % [
						Money.fmt(alg_amount), benefit_months], {"pause": true})


func _update_score(w: GameWorld) -> void:
	var on_time := true
	for l in loans:
		if int(l["arrears"]) > 0 or str(l["status"]) != "laufend":
			on_time = false
	if on_time:
		score = minf(99.0, score + 0.15)
	if giro < 0 and dispo_limit(w) > 0 and -giro > roundi(dispo_limit(w) * 0.8):
		score = maxf(0.0, score - 0.5)


## Zahlungsunfähigkeit: nach 3 Monaten Rückstand Pfändung, ohne Vermögen Privatinsolvenz
func _check_solvency(w: GameWorld) -> void:
	var limit := -dispo_limit(w)
	var shortfall := maxi(0, limit - giro)
	for l in loans:
		shortfall += int(l["arrears"])
		if str(l["status"]) == "gekündigt":
			shortfall += int(l["balance"])
	if shortfall <= 0:
		distress_months = 0
		return
	distress_months += 1
	if distress_months == 1:
		w.post_news("spieler", "Achtung: Dir fehlen %s, um deine Zahlungen zu leisten. Beschaffe Liquidität (Tagesgeld, Aktien verkaufen)." % \
				Money.fmt(shortfall), {"pause": true})
	if distress_months < 3:
		return
	var liquid := tagesgeld + depot_value(w)
	if liquid >= shortfall:
		_garnish(w, shortfall)
		distress_months = 0
		score = maxf(0.0, score - 20.0)
		w.post_news("spieler", "Pfändung: Gläubiger haben %s aus deinem Vermögen eingezogen." % Money.fmt(shortfall),
				{"pause": true})
	else:
		insolvent = true
		w.post_news("spieler", "Privatinsolvenz! Deine Schulden übersteigen dein Vermögen dauerhaft.",
				{"pause": true, "game_over": true})


func _garnish(w: GameWorld, amount: int) -> void:
	var take := mini(tagesgeld, amount)
	tagesgeld -= take
	giro += take
	var need := amount - take
	for t in positions.keys():
		if need <= 0:
			break
		var s: Stock = w.exchange.by_ticker.get(t)
		if s == null or not s.listed:
			continue
		var n := mini(shares_held(t), ceili(Money.eur(need) / maxf(s.price * 0.98, 0.01)))
		var res := _execute(w, {"ticker": t, "side": "sell", "shares": n, "kind": "market"}, "Pfändung")
		if res["ok"]:
			need -= int(res["net"])
	# Rückstände aus dem Erlös bedienen
	for l in loans:
		var a: int = l["arrears"]
		if str(l["status"]) == "gekündigt":
			a += int(l["balance"])
		var pay := mini(a, maxi(0, giro))
		giro -= pay
		if str(l["status"]) == "gekündigt":
			l["balance"] = maxi(0, int(l["balance"]) + int(l["arrears"]) - pay)
			l["arrears"] = 0
		else:
			l["arrears"] = a - pay
			l["missed"] = 0


# ================================================================ Wertpapiere

## Vorschau einer Order (Kurs, Volumen, Gebühr, geschätzte Steuer). Bucht nichts.
func preview_order(w: GameWorld, ticker: String, side: String, shares: int) -> Dictionary:
	var s: Stock = w.exchange.by_ticker.get(ticker)
	if s == null or not s.listed or shares <= 0:
		return {}
	var is_buy := side == "buy"
	var est := w.exchange.estimate_fill(ticker, shares, is_buy)
	var mk: float = broker()["price_markup"]
	var px: float = float(est["avg_price"]) * (1.0 + mk if is_buy else 1.0 - mk)
	var value := Money.c(px * shares)
	var fee := order_fee(Money.eur(value))
	var out := {"price": px, "value": value, "fee": fee, "impact_pct": est["impact_pct"]}
	if is_buy:
		out["total"] = value + fee
	else:
		var basis := _fifo_cost(ticker, shares)
		var gain := value - fee - basis
		out["gain"] = gain
		out["tax_est"] = _tax_on_gain_estimate(w, gain)
		out["total"] = value - fee
	return out


func place_order(w: GameWorld, ticker: String, side: String, shares: int, kind: String,
		limit: float, validity: String) -> Dictionary:
	var s: Stock = w.exchange.by_ticker.get(ticker)
	if s == null or not s.listed:
		return _fail("Wertpapier nicht handelbar.")
	if shares <= 0:
		return _fail("Stückzahl muss größer als 0 sein.")
	if side != "buy" and side != "sell":
		return _fail("Ungültige Orderrichtung.")
	if kind != "market" and limit <= 0.0:
		return _fail("Bitte ein Limit bzw. einen Stoppkurs angeben.")
	if side == "sell":
		var reserved := 0
		for o in orders:
			if str(o["ticker"]) == ticker and str(o["side"]) == "sell":
				reserved += int(o["shares"])
		if shares + reserved > shares_held(ticker):
			return _fail("Du hast nur %d Stück im Depot (davon %d bereits in offenen Verkaufsorders)." % [
					shares_held(ticker), reserved])
	else:
		var pv := preview_order(w, ticker, side, shares)
		var px: float = limit if kind == "limit" else float(pv["price"])
		var need := Money.c(px * shares) + order_fee(px * shares)
		if need > giro:
			return _fail("Nicht genug Guthaben auf dem Girokonto (benötigt ca. %s)." % Money.fmt(need))
	var o := {"id": next_order_id, "ticker": ticker, "side": side, "shares": shares, "kind": kind,
			"limit": limit, "validity": validity, "created": w.calendar.day_index,
			"expires": w.calendar.day_index + 365 if validity == "gtc" else -1}
	next_order_id += 1
	if w.calendar.is_trading_day():
		var res := _try_execute(w, o)
		if res.get("ok", false):
			return res
		if kind == "market":
			return res
	orders.append(o)
	return _ok("Order aufgegeben: %s %d %s (%s)." % [_side_de(side), shares, ticker, _kind_de(o)])


func cancel_order(w: GameWorld, id: int) -> Dictionary:
	for o in orders:
		if int(o["id"]) == id:
			orders.erase(o)
			return _ok("Order gelöscht.")
	return _fail("Order nicht gefunden.")


static func _side_de(side: String) -> String:
	return "Kauf" if side == "buy" else "Verkauf"


static func _kind_de(o: Dictionary) -> String:
	match str(o["kind"]):
		"limit":
			return "Limit %s" % _eur2(float(o["limit"]))
		"stop":
			return "Stopp %s" % _eur2(float(o["limit"]))
	return "Bestens" if str(o["side"]) == "buy" else "Billigst"


static func _eur2(v: float) -> String:
	return ("%.2f €" % v).replace(".", ",")


## Prüft Ordertrigger nach dem Handelstag (Schlusskurs) und führt aus.
func process_orders(w: GameWorld) -> void:
	_book_out_delisted(w)
	var keep: Array[Dictionary] = []
	for o in orders:
		var res := _try_execute(w, o)
		if res.get("ok", false):
			continue
		if res.get("cancel", false):
			w.post_news("spieler", "Order gestrichen: %s" % str(res["msg"]), {"pause": true})
			continue
		var exp: int = o["expires"]
		if exp == -1:
			# Tagesorder: gilt für den nächsten Handelstag nach der Aufgabe
			if w.calendar.day_index > int(o["created"]):
				w.post_news("spieler", "Tagesorder verfallen: %s %d %s." % [_side_de(str(o["side"])), int(o["shares"]), str(o["ticker"])])
				continue
		elif w.calendar.day_index > exp:
			w.post_news("spieler", "Order abgelaufen: %s %d %s." % [_side_de(str(o["side"])), int(o["shares"]), str(o["ticker"])])
			continue
		keep.append(o)
	orders = keep


func _try_execute(w: GameWorld, o: Dictionary) -> Dictionary:
	var t := str(o["ticker"])
	var s: Stock = w.exchange.by_ticker.get(t)
	if s == null or not s.listed:
		return {"ok": false, "cancel": true, "msg": "%s wird nicht mehr gehandelt." % t}
	var is_buy := str(o["side"]) == "buy"
	var lim: float = o["limit"]
	match str(o["kind"]):
		"limit":
			if is_buy and s.price > lim:
				return _fail("Limit nicht erreicht.")
			if not is_buy and s.price < lim:
				return _fail("Limit nicht erreicht.")
		"stop":
			if is_buy and s.price < lim:
				return _fail("Stopp nicht ausgelöst.")
			if not is_buy and s.price > lim:
				return _fail("Stopp nicht ausgelöst.")
	return _execute(w, o, "")


func _execute(w: GameWorld, o: Dictionary, note: String) -> Dictionary:
	var t := str(o["ticker"])
	var shares: int = o["shares"]
	var is_buy := str(o["side"]) == "buy"
	var pv := preview_order(w, t, str(o["side"]), shares)
	if pv.is_empty():
		return _fail("Keine Ausführung möglich.")
	var px: float = pv["price"]
	if str(o["kind"]) == "limit":
		px = minf(px, float(o["limit"])) if is_buy else maxf(px, float(o["limit"]))
	var value := Money.c(px * shares)
	var fee := order_fee(Money.eur(value))
	if is_buy:
		if value + fee > giro:
			return {"ok": false, "cancel": true, "msg": "Kauf %d %s: nicht genug Guthaben." % [shares, t]}
		w.exchange.execute_order(t, shares, true)
		giro -= value + fee
		if not positions.has(t):
			positions[t] = [] as Array[Dictionary]
		var lots: Array = positions[t]
		lots.append({"shares": shares, "cost": value + fee, "day": w.calendar.day_index})
		fees_total += fee
		_log(w, "kauf", t, shares, px, fee, 0, -(value + fee), note)
		w.post_news("spieler", "Order ausgeführt: Kauf %d %s zu %s (Gebühr %s)." % [shares, t, _eur2(px), Money.fmt(fee)],
				{"pause": true, "ticker": t})
		return _ok("Gekauft: %d %s zu %s." % [shares, t, _eur2(px)], {"net": -(value + fee)})
	shares = mini(shares, shares_held(t))
	if shares <= 0:
		return {"ok": false, "cancel": true, "msg": "Keine Aktien %s im Depot." % t}
	w.exchange.execute_order(t, shares, false)
	var basis := _fifo_remove(t, shares)
	var proceeds := value - fee
	var gain := proceeds - basis
	var tax := _tax_on_gain(w, gain)
	giro += proceeds - tax
	realized_year += gain
	fees_total += fee
	_log(w, "verkauf", t, shares, px, fee, tax, proceeds - tax, note)
	w.post_news("spieler", "Order ausgeführt: Verkauf %d %s zu %s. Ergebnis %s, Steuer %s." % [
			shares, t, _eur2(px), Money.fmt(gain), Money.fmt(tax)], {"pause": true, "ticker": t})
	return _ok("Verkauft: %d %s zu %s." % [shares, t, _eur2(px)], {"net": proceeds - tax})


func _fifo_cost(t: String, shares: int) -> int:
	var c := 0
	var left := shares
	if not positions.has(t):
		return 0
	for lot in positions[t]:
		if left <= 0:
			break
		var n := mini(left, int(lot["shares"]))
		c += roundi(float(int(lot["cost"])) * n / int(lot["shares"]))
		left -= n
	return c


func _fifo_remove(t: String, shares: int) -> int:
	var c := 0
	var left := shares
	var lots: Array = positions[t]
	while left > 0 and not lots.is_empty():
		var lot: Dictionary = lots[0]
		var n := mini(left, int(lot["shares"]))
		if n == int(lot["shares"]):
			c += int(lot["cost"])
			lots.remove_at(0)
		else:
			var part := roundi(float(int(lot["cost"])) * n / int(lot["shares"]))
			c += part
			lot["cost"] = int(lot["cost"]) - part
			lot["shares"] = int(lot["shares"]) - n
		left -= n
	if lots.is_empty():
		positions.erase(t)
	return c


## Wertlos gewordene Aktien insolventer Firmen ausbuchen (Verlust in den Aktientopf)
func _book_out_delisted(w: GameWorld) -> void:
	for t in positions.keys():
		var s: Stock = w.exchange.by_ticker.get(t)
		if s != null and s.listed:
			continue
		var n := shares_held(t)
		var basis := cost_basis(t)
		positions.erase(t)
		pot_stocks += basis
		realized_year -= basis
		_log(w, "ausbuchung", t, n, 0.0, 0, 0, 0, "Insolvenz – wertlos ausgebucht")
		w.post_news("spieler", "%d Aktien %s wurden nach der Insolvenz wertlos ausgebucht. Verlust %s (verrechenbar)." % [
				n, t, Money.fmt(basis)], {"pause": true})


func on_dividend(w: GameWorld, ticker: String, dps: float) -> void:
	var n := shares_held(ticker)
	if n <= 0 or dps <= 0.0:
		return
	var gross := Money.c(dps * n)
	var tax := _tax_on_income(w, gross)
	giro += gross - tax
	dividends_year += gross
	_log(w, "dividende", ticker, n, dps, 0, tax, gross - tax, "")
	w.post_news("spieler", "Dividende %s: %s brutto, %s netto nach Steuern." % [ticker, Money.fmt(gross), Money.fmt(gross - tax)])


# ================================================================ Abgeltungssteuer

func _allowance_left(w: GameWorld) -> int:
	return maxi(0, freistellung - allowance_used)


## Veräußerungsgewinn/-verlust aus Aktien versteuern. Gibt die einbehaltene Steuer zurück.
func _tax_on_gain(w: GameWorld, gain: int) -> int:
	if gain <= 0:
		pot_stocks += -gain
		return 0
	var g := gain
	var use := mini(g, pot_stocks)
	pot_stocks -= use
	g -= use
	use = mini(g, pot_other)
	pot_other -= use
	g -= use
	use = mini(g, _allowance_left(w))
	allowance_used += use
	g -= use
	var tax := roundi(g * w.country.capital_tax_rate())
	tax_year += tax
	tax_total += tax
	return tax


func _tax_on_gain_estimate(w: GameWorld, gain: int) -> int:
	if gain <= 0:
		return 0
	var g := maxi(0, gain - pot_stocks - pot_other - _allowance_left(w))
	return roundi(g * w.country.capital_tax_rate())


## Dividenden und Zinsen (allgemeiner Topf). Gibt die einbehaltene Steuer zurück.
func _tax_on_income(w: GameWorld, amount: int) -> int:
	var g := amount
	var use := mini(g, pot_other)
	pot_other -= use
	g -= use
	use = mini(g, _allowance_left(w))
	allowance_used += use
	g -= use
	var tax := roundi(g * w.country.capital_tax_rate())
	tax_year += tax
	tax_total += tax
	return tax


func _log(w: GameWorld, kind: String, ticker: String, shares: int, price: float, fee: int,
		tax: int, amount: int, note: String) -> void:
	transactions.append({"day": w.calendar.day_index, "date": w.calendar.date_de(), "kind": kind,
			"ticker": ticker, "shares": shares, "price": price, "fee": fee, "tax": tax,
			"amount": amount, "note": note})
	if transactions.size() > MAX_TRANSACTIONS:
		transactions.remove_at(0)
