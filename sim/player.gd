class_name Player
extends RefCounted
## Die Spielfigur auf Ebene 1 (Privatperson): Job, Girokonto mit Dispo, Tagesgeld,
## Konsumkredite mit Bonität, Wertpapierdepot mit Orders und Abgeltungssteuer.
## Alle Geldbeträge in Cent (int). Änderungen laufen über handle_action(), damit
## Spielstände durch Wiederholen der Aktionen exakt rekonstruiert werden können.

const MAX_TRANSACTIONS := 300
const CRYPTO_FEE := 0.005  ## Gebühr der Kryptobörse
const WALLET_FEE := 2.0  ## Netzwerkgebühr je Übertragung (Euro)
const FUND_EXEMPTION := 0.3  ## Teilfreistellung Aktienfonds
const PRIVATE_FREIGRENZE := 1000.0  ## Freigrenze private Veräußerungsgeschäfte (Euro)
const MARGIN_ADD := 3.0  ## Aufschlag Wertpapierkredit auf den Leitzins
const MARGIN_MIN_DEPOT := 5000.0
const SHORT_MIN_NET_WORTH := 25000.0
const SHORT_MARGIN := 1.3  ## Sicherheiten je Euro Leerverkaufswert

var name := "Spieler"
var birth_year := 2005
var job_title := ""
var employed := true
var gross_base := 0.0  ## Monatsbrutto in Euro beim Lohnindex wage_ref
var wage_ref := 1.0
var fixed_base := 0.0  ## Fixkosten in Euro beim Preisindex cpi_ref
var rent_base := 0.0  ## darin enthaltene Kaltmiete der eigenen Wohnung (entfällt bei Eigennutzung)
var cpi_ref := 1.0
var gross_year := 0  ## Bruttolohn im laufenden Jahr (Cent) für den Steuerbescheid
var loss_carry := 0  ## Verlustvortrag Einkommensteuer (Cent)
var gross_year_last := 0
var last_assessment: Dictionary = {}
var re := RealEstatePortfolio.new()
var biz := Enterprise.new()
var gz_months := 0  ## Gründungszuschuss: verbleibende Monate
var gz_amount := 0
var est_prepay := 0  ## Einkommensteuer-Vorauszahlung je Quartal (Cent)
var est_prepaid_year := 0
var needy_limit := 15000.0  ## Schonvermögen für Grundsicherung (Euro, Startpreise)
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
var shorts: Dictionary = {}  ## Ticker -> {"shares", "proceeds" (gesperrter Erlös), "day"}
var margin_enabled := false
var margin_debt := 0
var margin_call_days := -1
var crypto_wallet := false
var orders: Array[Dictionary] = []
var next_order_id := 1
var next_loan_id := 1

# Steuern (Cent)
var freistellung := 0
var allowance_used := 0
var pot_stocks := 0  ## Aktienverlusttopf
var pot_other := 0  ## allgemeiner Verlusttopf
var pot_private := 0  ## Verlustvortrag private Veräußerungsgeschäfte
var private_gains_year := 0  ## steuerpflichtige private Veräußerungsgewinne im laufenden Jahr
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
	rent_base = float(start.get("rent_month", 0.0))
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
	biz.setup(w)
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
	if gz_months > 0:
		return gz_amount
	if alg_months_left > 0:
		return alg_amount
	if needy(w):
		return Money.c(basic_income * w.macro.cpi / cpi_ref)
	return 0


## Grundsicherung nur bei Bedürftigkeit: kaum Vermögen und kein laufendes Gewerbe
func needy(w: GameWorld) -> bool:
	if not biz.businesses.is_empty():
		return false
	return giro + tagesgeld + depot_value(w) + biz.cash < Money.c(needy_limit * w.macro.cpi / cpi_ref)


func fixed_costs(w: GameWorld) -> int:
	var fc := Money.c(fixed_base * w.macro.cpi / cpi_ref)
	if re.self_used() != null:
		fc -= rent_saving(w)
	return fc


## Kaltmiete, die bei Eigennutzung einer eigenen Wohnung wegfällt (Cent)
func rent_saving(w: GameWorld) -> int:
	return Money.c(rent_base * w.macro.cpi / cpi_ref)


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
	var s := w.instrument(ticker)
	if s == null:
		return 0
	return Money.c(shares_held(ticker) * (s.price if s.listed else s.final_price))


func depot_value(w: GameWorld) -> int:
	var v := 0
	for t in positions.keys():
		v += position_value(w, t)
	return v


func net_worth(w: GameWorld) -> int:
	return giro + tagesgeld + depot_value(w) - loan_balance() - margin_debt \
			+ short_collateral() - short_value(w) + re.value(w) - re.debt() + biz.equity()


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
	if type.begins_with("re_"):
		return re.handle(w, self, type, p)
	if type.begins_with("biz_"):
		return biz.handle(w, self, type, p)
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
		"margin":
			return set_margin(w, bool(p["on"]))
		"margin_repay":
			return repay_margin(w, Money.c(float(p["amount"])))
		"crypto_wallet":
			return set_crypto_wallet(w, bool(p["on"]))
	return _fail("Unbekannte Aktion: " + type)


static func _ok(msg: String, extra: Dictionary = {}) -> Dictionary:
	var d := {"ok": true, "msg": msg}
	d.merge(extra)
	return d


static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "msg": msg}


# ================================================================ Monatsablauf

func _reset_month() -> void:
	_month = {"income": 0, "fixed": 0, "loans": 0, "interest": 0, "events": 0, "tax": 0,
			"rent": 0, "re_costs": 0, "mortgage": 0, "draw": 0, "social": 0, "est": 0}


func month_end(w: GameWorld) -> void:
	if insolvent:
		return
	# Einkommen
	var inc := net_income_month(w)
	giro += inc
	if employed:
		gross_year += Money.c(gross_month(w))
	_month["income"] = int(_month["income"]) + inc
	if not employed and gz_months > 0:
		gz_months -= 1
		if gz_months == 0:
			w.post_news("spieler", "Der Gründungszuschuss ist ausgelaufen. Ab jetzt lebst du von deinen Entnahmen.", {"pause": true})
	elif not employed and alg_months_left > 0:
		alg_months_left -= 1
		if alg_months_left == 0:
			w.post_news("spieler", "Dein Arbeitslosengeld läuft aus. Du erhältst nun Grundsicherung.", {"pause": true})
	# Gewerbe: Monatsabschluss, Entnahmen, Krankenversicherung als Selbstständiger
	var mo := w.calendar.month - 1 if w.calendar.month > 1 else 12
	biz.month_end(w, self, mo)
	if not employed and not biz.businesses.is_empty():
		var kv := biz.health_insurance(w)
		giro -= kv
		_month["social"] = int(_month["social"]) + kv
	if est_prepay > 0 and mo % 3 == 0:
		giro -= est_prepay
		est_prepaid_year += est_prepay
		_month["est"] = int(_month["est"]) + est_prepay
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
	_margin_month(w)
	_loans_month(w)
	re.month_end(w, self)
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
	_income_tax_year_end(w)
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
	var rents := roundi(re.rents_month() * RealEstatePortfolio.BANK_RENT_SHARE)
	var free := net_income_month(w) + rents - fixed_costs(w) - loan_payments() - re.payments()
	var max_service := roundi((net_income_month(w) + rents) * float(w.country.banking["max_debt_service_ratio"]))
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


## Sofort fällige Forderung (z. B. Restschuld nach Zwangsversteigerung) als gekündigter Kredit
func add_called_debt(w: GameWorld, amount: int, label: String) -> void:
	loans.append({
		"id": next_loan_id, "label": label, "principal": amount, "balance": amount,
		"rate": w.macro.policy_rate + 5.0, "months": 1, "months_left": 0, "payment": 0,
		"arrears": 0, "missed": 2, "status": "gekündigt", "start_day": w.calendar.day_index, "called_months": 0,
	})
	next_loan_id += 1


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
	if employed or not biz.businesses.is_empty():
		return  # Selbstständige suchen keinen Job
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
	if re.arrears() > 0:
		on_time = false
	if on_time:
		score = minf(99.0, score + 0.15)
	if giro < 0 and dispo_limit(w) > 0 and -giro > roundi(dispo_limit(w) * 0.8):
		score = maxf(0.0, score - 0.5)


## Zahlungsunfähigkeit: nach 3 Monaten Rückstand Pfändung, ohne Vermögen Privatinsolvenz
func _check_solvency(w: GameWorld) -> void:
	var limit := -dispo_limit(w)
	var shortfall := maxi(0, limit - giro) + re.arrears()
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
		var s := w.instrument(t)
		if s == null or not s.listed or s.price <= 0.0:
			continue
		var n := mini(shares_held(t), ceili(Money.eur(need) / maxf(s.price * 0.98, 0.0001)))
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

func trade_fee(inst: Instrument, value_eur: float, is_buy: bool) -> int:
	if inst.kind == "krypto":
		var f := maxf(1.0, value_eur * CRYPTO_FEE)
		if not is_buy and crypto_wallet:
			f += WALLET_FEE
		return Money.c(f)
	return order_fee(value_eur)


## Vorschau einer Order (Kurs, Volumen, Gebühr, geschätzte Steuer). Bucht nichts.
## mode: "buy", "sell", "short" (Leerverkauf) oder "cover" (Eindeckung)
func preview_order(w: GameWorld, ticker: String, side: String, shares: int) -> Dictionary:
	var inst := w.instrument(ticker)
	if inst == null or not inst.listed or shares <= 0:
		return {}
	var is_buy := side == "buy"
	var est := inst.estimate_fill(shares, is_buy)
	var mk := 0.0 if inst.kind == "krypto" else float(broker()["price_markup"])
	var px: float = float(est["avg_price"]) * (1.0 + mk if is_buy else 1.0 - mk)
	var value := Money.c(px * shares)
	var fee := trade_fee(inst, Money.eur(value), is_buy)
	var out := {"price": px, "value": value, "fee": fee, "impact_pct": est["impact_pct"], "tax_est": 0, "tax_note": ""}
	if is_buy:
		out["total"] = value + fee
		if shorts.has(ticker):
			out["mode"] = "cover"
			var release := _short_release(ticker, mini(shares, int(shorts[ticker]["shares"])))
			out["gain"] = release - value - fee
			out["tax_est"] = _tax_estimate(w, inst, int(out["gain"]), [] as Array[Dictionary])
		else:
			out["mode"] = "buy"
			out["margin_needed"] = maxi(0, value + fee - maxi(giro, 0))
	else:
		out["total"] = value - fee
		if shares_held(ticker) > 0:
			out["mode"] = "sell"
			var lots := _fifo_detail(ticker, mini(shares, shares_held(ticker)))
			var basis := 0
			for lot in lots:
				basis += int(lot["cost"])
			out["gain"] = value - fee - basis
			out["tax_est"] = _tax_estimate(w, inst, int(out["gain"]), lots)
			if inst.tax_class == Instrument.TaxClass.PRIVAT:
				out["tax_note"] = _private_note(w, lots)
		else:
			out["mode"] = "short"
	return out


func place_order(w: GameWorld, ticker: String, side: String, shares: int, kind: String,
		limit: float, validity: String) -> Dictionary:
	var inst := w.instrument(ticker)
	if inst == null or not inst.listed:
		return _fail("Wertpapier nicht handelbar.")
	if shares <= 0:
		return _fail("Stückzahl muss größer als 0 sein.")
	if side != "buy" and side != "sell":
		return _fail("Ungültige Orderrichtung.")
	if kind != "market" and limit <= 0.0:
		return _fail("Bitte ein Limit bzw. einen Stoppkurs angeben.")
	var pv := preview_order(w, ticker, side, shares)
	var px: float = limit if kind == "limit" else float(pv["price"])
	var value := Money.c(px * shares)
	if side == "sell":
		var held := shares_held(ticker)
		var reserved := 0
		for o in orders:
			if str(o["ticker"]) == ticker and str(o["side"]) == "sell":
				reserved += int(o["shares"])
		if held > 0:
			if shares + reserved > held:
				return _fail("Du hast nur %d Stück im Depot (davon %d bereits in offenen Verkaufsorders)." % [held, reserved])
		else:
			var r := _check_short(w, inst, value + Money.c(reserved * px))
			if not r["ok"]:
				return r
	else:
		if shorts.has(ticker):
			if shares > int(shorts[ticker]["shares"]):
				return _fail("Du bist mit %d Stück leerverkauft – höchstens so viele kannst du eindecken." % int(shorts[ticker]["shares"]))
		else:
			var need := value + trade_fee(inst, Money.eur(value), true)
			if need > giro:
				var r2 := _check_margin_buy(w, inst, need, value)
				if not r2["ok"]:
					return r2
	var o := {"id": next_order_id, "ticker": ticker, "side": side, "shares": shares, "kind": kind,
			"limit": limit, "validity": validity, "created": w.calendar.day_index,
			"expires": w.calendar.day_index + 365 if validity == "gtc" else -1}
	next_order_id += 1
	if w.calendar.is_trading_day() or inst.trades_daily:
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
	if absf(v) < 1.0 and v != 0.0:
		return Money.num(v, 4) + " €"
	return Money.num(v, 2) + " €"


## Prüft Ordertrigger (Schlusskurs) und führt aus. Krypto auch an Tagen ohne Börsenhandel.
func process_orders(w: GameWorld, trading: bool = true) -> void:
	if insolvent:
		return
	if trading:
		_book_out_delisted(w)
	var keep: Array[Dictionary] = []
	for o in orders:
		var inst := w.instrument(str(o["ticker"]))
		if inst != null and inst.listed and not trading and not inst.trades_daily:
			keep.append(o)
			continue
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
	if trading:
		_margin_check(w)


func _try_execute(w: GameWorld, o: Dictionary) -> Dictionary:
	var t := str(o["ticker"])
	var s := w.instrument(t)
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
	var inst := w.instrument(t)
	var shares: int = o["shares"]
	var is_buy := str(o["side"]) == "buy"
	var pv := preview_order(w, t, str(o["side"]), shares)
	if pv.is_empty():
		return _fail("Keine Ausführung möglich.")
	var px: float = pv["price"]
	if str(o.get("kind", "market")) == "limit":
		px = minf(px, float(o["limit"])) if is_buy else maxf(px, float(o["limit"]))
	var value := Money.c(px * shares)
	var fee := trade_fee(inst, Money.eur(value), is_buy)
	if is_buy:
		if shorts.has(t):
			return _cover(w, inst, shares, px, value, fee, note)
		var need := value + fee
		if need > giro:
			var shortfall := need - maxi(giro, 0)
			if not margin_enabled or _capacity_with(w, roundi(value * inst.collateral_rate), 0, -maxi(giro, 0), shortfall, 0) < 0:
				return {"ok": false, "cancel": true, "msg": "Kauf %d %s: nicht genug Guthaben bzw. Kreditrahmen." % [shares, t]}
			margin_debt += shortfall
			giro -= need - shortfall
		else:
			giro -= need
		inst.apply_impact(shares, true)
		if not positions.has(t):
			positions[t] = [] as Array[Dictionary]
		var lots: Array = positions[t]
		lots.append({"shares": shares, "cost": value + fee, "day": w.calendar.day_index})
		fees_total += fee
		_log(w, "kauf", t, shares, px, fee, 0, -(value + fee), note)
		w.post_news("spieler", "Order ausgeführt: Kauf %d %s zu %s (Gebühr %s)." % [shares, t, _eur2(px), Money.fmt(fee)],
				{"pause": true, "ticker": t})
		return _ok("Gekauft: %d %s zu %s." % [shares, t, _eur2(px)], {"net": -(value + fee)})
	var held := shares_held(t)
	if held <= 0:
		if note != "":
			return {"ok": false, "cancel": true, "msg": "Keine %s im Depot." % t}
		return _short_sell(w, inst, shares, px, value, fee)
	if shares > held:
		shares = held
		value = Money.c(px * shares)
		fee = trade_fee(inst, Money.eur(value), false)
	inst.apply_impact(shares, false)
	var lots2 := _fifo_remove_detail(t, shares)
	var proceeds := value - fee
	var tax := _tax_disposal(w, inst, lots2, proceeds)
	_credit(proceeds - tax)
	fees_total += fee
	_log(w, "verkauf", t, shares, px, fee, tax, proceeds - tax, note)
	var basis := 0
	for lot in lots2:
		basis += int(lot["cost"])
	w.post_news("spieler", "Order ausgeführt: Verkauf %d %s zu %s. Ergebnis %s, Steuer %s." % [
			shares, t, _eur2(px), Money.fmt(proceeds - basis), Money.fmt(tax)], {"pause": true, "ticker": t})
	return _ok("Verkauft: %d %s zu %s." % [shares, t, _eur2(px)], {"net": proceeds - tax})


## Gutschrift: zuerst wird ein Wertpapierkredit getilgt, der Rest geht aufs Girokonto
func _credit(amount: int) -> void:
	if amount > 0 and margin_debt > 0:
		var r := mini(margin_debt, amount)
		margin_debt -= r
		amount -= r
	giro += amount


func _fifo_detail(t: String, shares: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var left := shares
	if not positions.has(t):
		return out
	for lot in positions[t]:
		if left <= 0:
			break
		var n := mini(left, int(lot["shares"]))
		out.append({"shares": n, "cost": roundi(float(int(lot["cost"])) * n / int(lot["shares"])), "day": int(lot["day"])})
		left -= n
	return out


func _fifo_cost(t: String, shares: int) -> int:
	var c := 0
	for lot in _fifo_detail(t, shares):
		c += int(lot["cost"])
	return c


## Entnimmt Lose nach FIFO. Gibt die entnommenen Teil-Lose zurück.
func _fifo_remove_detail(t: String, shares: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var left := shares
	var lots: Array = positions[t]
	while left > 0 and not lots.is_empty():
		var lot: Dictionary = lots[0]
		var n := mini(left, int(lot["shares"]))
		if n == int(lot["shares"]):
			out.append({"shares": n, "cost": int(lot["cost"]), "day": int(lot["day"])})
			lots.remove_at(0)
		else:
			var part := roundi(float(int(lot["cost"])) * n / int(lot["shares"]))
			out.append({"shares": n, "cost": part, "day": int(lot["day"])})
			lot["cost"] = int(lot["cost"]) - part
			lot["shares"] = int(lot["shares"]) - n
		left -= n
	if lots.is_empty():
		positions.erase(t)
	return out


## Wertlos gewordene Aktien insolventer Firmen ausbuchen; Leerverkäufe darauf schließen
func _book_out_delisted(w: GameWorld) -> void:
	for t in positions.keys():
		var s := w.instrument(t)
		if s == null or s.listed or s.kind != "aktie":
			continue
		var n := shares_held(t)
		var lots := _fifo_remove_detail(t, n)
		var basis := 0
		for lot in lots:
			basis += int(lot["cost"])
		_tax_disposal(w, s, lots, 0)
		_log(w, "ausbuchung", t, n, 0.0, 0, 0, 0, "Insolvenz – wertlos ausgebucht")
		w.post_news("spieler", "%d Aktien %s wurden nach der Insolvenz wertlos ausgebucht. Verlust %s (verrechenbar)." % [
				n, t, Money.fmt(basis)], {"pause": true})
	for t in shorts.keys():
		var s2 := w.instrument(t)
		if s2 == null or s2.listed:
			continue
		var sh: Dictionary = shorts[t]
		var gain := int(sh["proceeds"])
		var tax := _tax_on_gain(w, gain)
		giro += gain - tax
		realized_year += gain
		shorts.erase(t)
		_log(w, "eindeckung", t, int(sh["shares"]), 0.0, 0, tax, gain - tax, "Insolvenz – Leerverkauf geschlossen")
		w.post_news("spieler", "Dein Leerverkauf in %s wurde nach der Insolvenz geschlossen: Gewinn %s." % [t, Money.fmt(gain)], {"pause": true})


func on_dividend(w: GameWorld, ticker: String, dps: float) -> void:
	if shorts.has(ticker) and dps > 0.0:
		# Leerverkäufer zahlen die Dividende an den Verleiher (Kompensationszahlung)
		var comp := Money.c(dps * int(shorts[ticker]["shares"]))
		giro -= comp
		_log(w, "kompensation", ticker, int(shorts[ticker]["shares"]), dps, 0, 0, -comp, "Dividendenausgleich Leerverkauf")
	var n := shares_held(ticker)
	if n <= 0 or dps <= 0.0:
		return
	var gross := Money.c(dps * n)
	var tax := _tax_on_income(w, gross)
	_credit(gross - tax)
	dividends_year += gross
	_log(w, "dividende", ticker, n, dps, 0, tax, gross - tax, "")
	w.post_news("spieler", "Dividende %s: %s brutto, %s netto nach Steuern." % [ticker, Money.fmt(gross), Money.fmt(gross - tax)])


## Ereignisse der übrigen Anlageklassen (Kupons, Ausschüttungen, Fälligkeiten, Ausfälle)
func on_instrument_event(w: GameWorld, ev: Dictionary) -> void:
	if insolvent:
		return
	var t := str(ev.get("ticker", ""))
	var amount: float = ev.get("amount", 0.0)
	match str(ev["type"]):
		"coupon":
			var n := shares_held(t)
			if n > 0:
				var gross := Money.c(amount * n)
				var tax := _tax_on_income(w, gross)
				_credit(gross - tax)
				interest_year += gross
				_log(w, "kupon", t, n, amount, 0, tax, gross - tax, "")
				w.post_news("spieler", "Zinszahlung %s: %s brutto." % [t, Money.fmt(gross)])
		"distribution":
			var n2 := shares_held(t)
			if n2 > 0:
				var gross2 := Money.c(amount * n2)
				var tax2 := _tax_on_income(w, roundi(gross2 * (1.0 - FUND_EXEMPTION)))
				_credit(gross2 - tax2)
				dividends_year += gross2
				_log(w, "ausschuettung", t, n2, amount, 0, tax2, gross2 - tax2, "")
				w.post_news("spieler", "Ausschüttung %s: %s brutto, %s netto." % [t, Money.fmt(gross2), Money.fmt(gross2 - tax2)])
		"redemption", "expiry", "delisted":
			var n3 := shares_held(t)
			if n3 > 0:
				var inst := w.instrument(t)
				var proceeds := Money.c(amount * n3)
				var lots := _fifo_remove_detail(t, n3)
				var tax3 := _tax_disposal(w, inst, lots, proceeds)
				_credit(proceeds - tax3)
				var label := {"redemption": "rueckzahlung", "expiry": "faelligkeit", "delisted": "ausbuchung"}
				_log(w, str(label[ev["type"]]), t, n3, amount, 0, tax3, proceeds - tax3, "")
				w.post_news("spieler", "%s: %d × %s abgerechnet – Gutschrift %s." % [inst.title() if inst != null else t, n3,
						_eur2(amount), Money.fmt(proceeds - tax3)], {"pause": true})
		"hack":
			if crypto_wallet:
				w.post_news("spieler", "Deine Coins liegen in der eigenen Wallet und sind sicher.")
				return
			var lost := 0
			for t2 in positions.keys():
				var inst2 := w.instrument(t2)
				if inst2 != null and inst2.kind == "krypto":
					lost += position_value(w, t2)
					var n4 := shares_held(t2)
					positions.erase(t2)
					_log(w, "verlust", t2, n4, 0.0, 0, 0, 0, "Hackerangriff auf die Kryptobörse")
			if lost > 0:
				w.post_news("spieler", "Deine Coins auf der Kryptobörse im Wert von %s wurden gestohlen. Steuerlich nicht absetzbar." % Money.fmt(lost),
						{"pause": true})


func on_split(w: GameWorld, ticker: String, ratio: int) -> void:
	if positions.has(ticker):
		for lot in positions[ticker]:
			lot["shares"] = int(lot["shares"]) * ratio
	if shorts.has(ticker):
		shorts[ticker]["shares"] = int(shorts[ticker]["shares"]) * ratio
	for o in orders:
		if str(o["ticker"]) == ticker:
			o["shares"] = int(o["shares"]) * ratio
			o["limit"] = float(o["limit"]) / ratio
	if positions.has(ticker) or shorts.has(ticker):
		w.post_news("spieler", "Aktiensplit %s 1:%d – deine Stückzahl wurde angepasst." % [ticker, ratio])


## Kapitalerhöhung: Bezugsrechte werden automatisch verkauft (Anschaffungskosten 0)
func on_rights(w: GameWorld, ticker: String, value_per_share: float) -> void:
	var n := shares_held(ticker)
	if n <= 0 or value_per_share <= 0.0:
		return
	var gross := Money.c(n * value_per_share)
	var tax := _tax_on_gain(w, gross)
	_credit(gross - tax)
	realized_year += gross
	_log(w, "bezugsrechte", ticker, n, value_per_share, 0, tax, gross - tax, "automatisch verkauft")
	w.post_news("spieler", "Kapitalerhöhung %s: Deine Bezugsrechte wurden für %s verkauft." % [ticker, Money.fmt(gross)])


# ================================================================ Wertpapierkredit und Leerverkauf

func collateral_value(w: GameWorld) -> int:
	var v := 0
	for t in positions.keys():
		var inst := w.instrument(t)
		if inst != null and inst.listed:
			v += roundi(position_value(w, t) * inst.collateral_rate)
	return v


func short_value(w: GameWorld) -> int:
	var v := 0
	for t in shorts.keys():
		var inst := w.instrument(t)
		if inst != null:
			v += Money.c(int(shorts[t]["shares"]) * (inst.price if inst.listed else inst.final_price))
	return v


func short_collateral() -> int:
	var v := 0
	for t in shorts.keys():
		v += int(shorts[t]["proceeds"])
	return v


func margin_requirement(w: GameWorld) -> int:
	return margin_debt + roundi(short_value(w) * SHORT_MARGIN)


## Freie Sicherheiten: positiv = Spielraum, negativ = Nachschusspflicht
func margin_capacity(w: GameWorld) -> int:
	return collateral_value(w) + short_collateral() + maxi(giro, 0) - margin_requirement(w)


func _capacity_with(w: GameWorld, d_coll: int, d_short_coll: int, d_giro_pos: int, d_debt: int, d_short_val: int) -> int:
	return collateral_value(w) + d_coll + short_collateral() + d_short_coll + maxi(giro, 0) + d_giro_pos \
			- (margin_debt + d_debt) - roundi((short_value(w) + d_short_val) * SHORT_MARGIN)


func margin_rate(w: GameWorld) -> float:
	return w.macro.policy_rate + MARGIN_ADD


func borrow_fee_rate(inst: Instrument) -> float:
	return 0.015 if inst.collateral_rate >= 0.6 else 0.04


func _check_margin_buy(w: GameWorld, inst: Instrument, need: int, value: int) -> Dictionary:
	if not margin_enabled:
		return _fail("Nicht genug Guthaben auf dem Girokonto (benötigt ca. %s). Tipp: Mit einem Wertpapierkredit kannst du Wertpapiere beleihen." % Money.fmt(need))
	var shortfall := need - maxi(giro, 0)
	var cap := _capacity_with(w, roundi(value * inst.collateral_rate), 0, -maxi(giro, 0), shortfall, 0)
	if cap < 0:
		return _fail("Wertpapierkredit reicht nicht: Es fehlen %s an Sicherheiten." % Money.fmt(-cap))
	return _ok("")


func _check_short(w: GameWorld, inst: Instrument, value: int) -> Dictionary:
	if not inst.shortable:
		return _fail("Du hast keine %s im Depot. Leerverkäufe sind nur bei Aktien und ETFs möglich." % inst.ticker)
	if not margin_enabled:
		return _fail("Du hast keine %s im Depot. Für Leerverkäufe brauchst du einen Wertpapierkredit (Bank & Job)." % inst.ticker)
	if net_worth(w) < Money.c(SHORT_MIN_NET_WORTH):
		return _fail("Leerverkäufe gibt es erst ab %s Nettovermögen." % Money.fmt(Money.c(SHORT_MIN_NET_WORTH)))
	var cap := _capacity_with(w, 0, value, 0, 0, value)
	if cap < 0:
		return _fail("Nicht genug Sicherheiten für den Leerverkauf: Es fehlen %s." % Money.fmt(-cap))
	return _ok("")


func set_margin(w: GameWorld, on: bool) -> Dictionary:
	if on:
		if margin_enabled:
			return _fail("Der Wertpapierkredit ist bereits freigeschaltet.")
		if depot_value(w) < Money.c(MARGIN_MIN_DEPOT):
			return _fail("Wertpapierkredit erst ab %s Depotwert." % Money.fmt(Money.c(MARGIN_MIN_DEPOT)))
		if score < 70.0:
			return _fail("Deine Bonität (%d) reicht nicht – mindestens 70 nötig." % roundi(score))
		margin_enabled = true
		return _ok("Wertpapierkredit freigeschaltet. Zins: Leitzins + %s." % Money.pct(MARGIN_ADD, 1))
	if margin_debt > 0 or not shorts.is_empty():
		return _fail("Erst Kredit zurückzahlen und Leerverkäufe schließen.")
	margin_enabled = false
	return _ok("Wertpapierkredit gekündigt.")


func repay_margin(w: GameWorld, amount: int) -> Dictionary:
	amount = mini(amount, margin_debt)
	if amount <= 0:
		return _fail("Kein offener Wertpapierkredit.")
	if giro < amount:
		return _fail("Nicht genug Guthaben auf dem Girokonto.")
	giro -= amount
	margin_debt -= amount
	return _ok("%s Wertpapierkredit getilgt." % Money.fmt(amount))


func set_crypto_wallet(w: GameWorld, on: bool) -> Dictionary:
	if on == crypto_wallet:
		return _fail("Keine Änderung.")
	var coins := 0
	for t in positions.keys():
		var inst := w.instrument(t)
		if inst != null and inst.kind == "krypto":
			coins += 1
	var fee := Money.c(WALLET_FEE) * coins
	if giro < fee:
		return _fail("Nicht genug Guthaben für die Netzwerkgebühren.")
	giro -= fee
	crypto_wallet = on
	var msg := "Coins in die eigene Wallet übertragen" if on else "Coins zurück auf die Kryptobörse übertragen"
	if fee > 0:
		msg += " (Gebühr %s)" % Money.fmt(fee)
	return _ok(msg + ".")


func _short_release(t: String, n: int) -> int:
	var sh: Dictionary = shorts[t]
	return roundi(float(int(sh["proceeds"])) * n / maxi(int(sh["shares"]), 1))


func _short_sell(w: GameWorld, inst: Instrument, shares: int, px: float, value: int, fee: int) -> Dictionary:
	var r := _check_short(w, inst, value)
	if not r["ok"]:
		return {"ok": false, "cancel": true, "msg": r["msg"]}
	inst.apply_impact(shares, false)
	var t := inst.ticker
	if not shorts.has(t):
		shorts[t] = {"shares": 0, "proceeds": 0, "day": w.calendar.day_index}
	var sh: Dictionary = shorts[t]
	sh["shares"] = int(sh["shares"]) + shares
	sh["proceeds"] = int(sh["proceeds"]) + value - fee
	fees_total += fee
	_log(w, "leerverkauf", t, shares, px, fee, 0, value - fee, "Erlös als Sicherheit gesperrt")
	w.post_news("spieler", "Leerverkauf ausgeführt: %d %s zu %s." % [shares, t, _eur2(px)], {"pause": true, "ticker": t})
	return _ok("Leerverkauft: %d %s zu %s." % [shares, t, _eur2(px)], {"net": 0})


func _cover(w: GameWorld, inst: Instrument, shares: int, px: float, value: int, fee: int, note: String) -> Dictionary:
	var t := inst.ticker
	var sh: Dictionary = shorts[t]
	var n := mini(shares, int(sh["shares"]))
	if n < shares:
		value = Money.c(px * n)
		fee = trade_fee(inst, Money.eur(value), true)
	var release := _short_release(t, n)
	var cost := value + fee
	var gain := release - cost
	var tax := 0
	if inst.tax_class == Instrument.TaxClass.FONDS:
		tax = _tax_other(w, roundi(gain * (1.0 - FUND_EXEMPTION)))
	else:
		tax = _tax_on_gain(w, gain)
	sh["shares"] = int(sh["shares"]) - n
	sh["proceeds"] = int(sh["proceeds"]) - release
	if int(sh["shares"]) <= 0:
		shorts.erase(t)
	giro += release - cost - tax
	realized_year += gain
	fees_total += fee
	inst.apply_impact(n, true)
	_log(w, "eindeckung", t, n, px, fee, tax, release - cost - tax, note)
	w.post_news("spieler", "Leerverkauf eingedeckt: %d %s zu %s. Ergebnis %s." % [n, t, _eur2(px), Money.fmt(gain)],
			{"pause": true, "ticker": t})
	return _ok("Eingedeckt: %d %s zu %s." % [n, t, _eur2(px)], {"net": release - cost - tax})


## Tägliche Prüfung der Sicherheiten: Nachschussforderung und Zwangsglattstellung
func _margin_check(w: GameWorld) -> void:
	if margin_debt <= 0 and shorts.is_empty():
		margin_call_days = -1
		return
	var cap := margin_capacity(w)
	if cap >= 0:
		if margin_call_days >= 0:
			w.post_news("spieler", "Nachschussforderung erledigt – deine Sicherheiten reichen wieder.")
		margin_call_days = -1
		return
	if margin_call_days < 0:
		margin_call_days = 0
		w.post_news("spieler", "NACHSCHUSSFORDERUNG: Deinen Krediten fehlen %s an Sicherheiten. Zahle Geld ein oder reduziere Positionen – sonst stellt der Broker in 3 Handelstagen zwangsweise glatt." % Money.fmt(-cap),
				{"pause": true})
		return
	margin_call_days += 1
	if margin_call_days < 3:
		return
	_liquidate(w)
	margin_call_days = -1


func _liquidate(w: GameWorld) -> void:
	var guard := 0
	while guard < 40:
		guard += 1
		if giro > 0 and margin_debt > 0:
			var r := mini(giro, margin_debt)
			giro -= r
			margin_debt -= r
		if margin_capacity(w) >= roundi(margin_requirement(w) * 0.05):
			break
		if not shorts.is_empty():
			var t: String = shorts.keys()[0]
			_execute(w, {"ticker": t, "side": "buy", "shares": int(shorts[t]["shares"]), "kind": "market"}, "Zwangsglattstellung")
			continue
		var best := ""
		var best_v := 0
		for t2 in positions.keys():
			var v := position_value(w, t2)
			var inst := w.instrument(t2)
			if inst != null and inst.listed and v > best_v:
				best = t2
				best_v = v
		if best == "":
			break
		_execute(w, {"ticker": best, "side": "sell", "shares": shares_held(best), "kind": "market"}, "Zwangsglattstellung")
	w.post_news("spieler", "Zwangsglattstellung: Der Broker hat Positionen verkauft bzw. eingedeckt, um deine Kredite zu sichern.",
			{"pause": true})
	# Ungedeckte Restschuld wird dem Girokonto belastet (dann greifen Dispo, Mahnung, Pfändung)
	if margin_debt > 0 and collateral_value(w) == 0 and shorts.is_empty():
		giro -= margin_debt
		w.post_news("spieler", "Nach dem Zwangsverkauf bleiben %s Schulden aus dem Wertpapierkredit – sie wurden deinem Girokonto belastet." % Money.fmt(margin_debt),
				{"pause": true})
		margin_debt = 0


## Monatliche Kosten für Wertpapierkredit und Wertpapierleihe
func _margin_month(w: GameWorld) -> void:
	if margin_debt > 0:
		var i := roundi(margin_debt * margin_rate(w) / 1200.0)
		margin_debt += i
		_month["interest"] = int(_month["interest"]) - i
	for t in shorts.keys():
		var inst := w.instrument(t)
		if inst == null or not inst.listed:
			continue
		var fee := roundi(int(shorts[t]["shares"]) * Money.c(inst.price) * borrow_fee_rate(inst) / 12.0)
		giro -= fee
		_month["interest"] = int(_month["interest"]) - fee


# ================================================================ Steuern

func _allowance_left(w: GameWorld) -> int:
	return maxi(0, freistellung - allowance_used)


## Steuer bei Veräußerung bzw. Rückzahlung nach Steuerart. Gibt die einbehaltene Steuer zurück.
func _tax_disposal(w: GameWorld, inst: Instrument, lots: Array[Dictionary], proceeds: int) -> int:
	var basis := 0
	var n := 0
	for lot in lots:
		basis += int(lot["cost"])
		n += int(lot["shares"])
	var gain := proceeds - basis
	realized_year += gain
	var tc: int = inst.tax_class if inst != null else Instrument.TaxClass.SONSTIGE
	match tc:
		Instrument.TaxClass.AKTIE:
			return _tax_on_gain(w, gain)
		Instrument.TaxClass.FONDS:
			return _tax_other(w, roundi(gain * (1.0 - FUND_EXEMPTION)))
		Instrument.TaxClass.PRIVAT:
			# Privates Veräußerungsgeschäft: nur innerhalb eines Jahres steuerpflichtig,
			# Abrechnung im Jahressteuerbescheid mit dem persönlichen Steuersatz
			for lot in lots:
				var part := roundi(float(proceeds) * int(lot["shares"]) / maxi(n, 1))
				if w.calendar.day_index - int(lot["day"]) <= 365:
					private_gains_year += part - int(lot["cost"])
			return 0
	return _tax_other(w, gain)


func _tax_estimate(w: GameWorld, inst: Instrument, gain: int, lots: Array[Dictionary]) -> int:
	var rate := w.country.capital_tax_rate()
	match inst.tax_class:
		Instrument.TaxClass.AKTIE:
			if gain <= 0:
				return 0
			return roundi(maxi(0, gain - pot_stocks - pot_other - _allowance_left(w)) * rate)
		Instrument.TaxClass.FONDS:
			var g := roundi(gain * (1.0 - FUND_EXEMPTION))
			return roundi(maxi(0, g - pot_other - _allowance_left(w)) * rate) if g > 0 else 0
		Instrument.TaxClass.PRIVAT:
			return 0
	return roundi(maxi(0, gain - pot_other - _allowance_left(w)) * rate) if gain > 0 else 0


func _private_note(w: GameWorld, lots: Array[Dictionary]) -> String:
	var free := 0
	var total := 0
	for lot in lots:
		total += int(lot["shares"])
		if w.calendar.day_index - int(lot["day"]) > 365:
			free += int(lot["shares"])
	if free == total:
		return "Haltefrist (1 Jahr) erfüllt – steuerfrei."
	return "%d von %d Stück unter 1 Jahr gehalten: Gewinn wird im Jahressteuerbescheid mit deinem persönlichen Steuersatz besteuert (Freigrenze 1.000 €)." % [total - free, total]


## Allgemeiner Topf (Anleihen, Fonds, Rohstoffe, Termingeschäfte): Verluste in den Topf, Gewinne versteuern
func _tax_other(w: GameWorld, gain: int) -> int:
	if gain < 0:
		pot_other += -gain
		return 0
	return _tax_on_income(w, gain)


## Aktiengewinn/-verlust versteuern. Gibt die einbehaltene Steuer zurück.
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


## Steuerpflichtige private Veräußerungsgewinne des Jahres nach Verlustverrechnung und Freigrenze
func _private_taxable(w: GameWorld) -> int:
	var g := private_gains_year
	private_gains_year = 0
	if g < 0:
		pot_private += -g
		return 0
	var use := mini(g, pot_private)
	pot_private -= use
	g -= use
	if g <= 0:
		return 0
	if g < Money.c(PRIVATE_FREIGRENZE):
		w.post_news("spieler", "Private Veräußerungsgewinne von %s liegen unter der Freigrenze von 1.000 € – steuerfrei." % Money.fmt(g))
		return 0
	return g


## Einkommensteuerbescheid: Lohn (schon versteuert) plus Gewerbe, Vermietung und private
## Veräußerungen. Gewerbesteuer wird angerechnet (4 × Messbetrag, § 35 EStG), Vorauszahlungen
## werden verrechnet. Die Differenz wird nachgezahlt bzw. erstattet.
func _income_tax_year_end(w: GameWorld) -> void:
	var priv := _private_taxable(w)
	var had_re := not re.properties.is_empty() or re.vv_result(re.vv) != 0
	var vv := re.close_tax_year()
	var bz := biz.close_year(w)
	var gw := int(bz.get("profit", 0))
	gross_year_last = gross_year
	var gy := gross_year
	gross_year = 0
	var prepaid := est_prepaid_year
	est_prepaid_year = 0
	if priv == 0 and vv == 0 and not had_re and bz.is_empty() and prepaid == 0:
		return
	var zve0 := w.country.zve_from_gross(Money.eur(gy) / 12.0) if gy > 0 else 0.0
	var other := Money.eur(priv + vv + gw - loss_carry)
	var zve1 := zve0 + other
	loss_carry = 0
	if zve1 < 0.0:
		loss_carry = Money.c(-zve1)
		zve1 = 0.0
	var c := w.country
	var t0 := c.income_tax_year(zve0)
	var t1 := c.income_tax_year(zve1)
	# Anrechnung der Gewerbesteuer, höchstens auf die tatsächlich gezahlte und die auf den Gewinn entfallende ESt
	var credit := 0.0
	if not bz.is_empty() and gw > 0:
		var tx: Dictionary = biz.cfg["tax"]
		credit = minf(Money.eur(int(bz["mess"])) * float(tx["trade_tax_credit_factor"]), Money.eur(int(bz["gewst"])))
		credit = minf(credit, maxf(0.0, t1 - c.income_tax_year(maxf(0.0, zve1 - Money.eur(gw)))))
	var e1 := maxf(0.0, t1 - credit)
	var tax := Money.c((e1 + c.soli_on_income_tax(e1)) - (t0 + c.soli_on_income_tax(t0)))
	var due := tax - prepaid
	giro -= due
	if tax > 0:
		tax_total += tax
	# Vorauszahlungen fürs neue Jahr (ab 400 € im Jahr)
	est_prepay = roundi(tax / 4.0) if tax >= Money.c(400.0) and (gw > 0 or vv > 0) else 0
	last_assessment = {"year": w.calendar.year - 1, "zve_salary": Money.c(zve0), "vv": vv, "private": priv, "business": gw,
			"credit": Money.c(credit), "gewst": int(bz.get("gewst", 0)), "carry": loss_carry, "tax": tax, "prepaid": prepaid,
			"due": due, "prepay": est_prepay}
	var parts: Array[String] = []
	if not bz.is_empty():
		parts.append("Gewerbe %s" % Money.fmt(gw))
	if vv != 0:
		parts.append("Vermietung %s" % Money.fmt(vv))
	if priv != 0:
		parts.append("private Veräußerungen %s" % Money.fmt(priv))
	var what := ", ".join(parts) if not parts.is_empty() else "keine weiteren Einkünfte"
	var pre := " (Vorauszahlungen %s verrechnet)" % Money.fmt(prepaid) if prepaid > 0 else ""
	if due > 0:
		w.post_news("spieler", "Einkommensteuerbescheid %d (%s): Nachzahlung %s%s." % [w.calendar.year - 1, what, Money.fmt(due), pre], {"pause": true})
	elif due < 0:
		w.post_news("spieler", "Einkommensteuerbescheid %d (%s): Erstattung %s%s." % [w.calendar.year - 1, what, Money.fmt(-due), pre], {"pause": true})
	if est_prepay > 0:
		w.post_news("spieler", "Das Finanzamt setzt Einkommensteuer-Vorauszahlungen von %s je Quartal fest." % Money.fmt(est_prepay))
	if loss_carry > 0:
		w.post_news("spieler", "Verlustvortrag ins nächste Jahr: %s." % Money.fmt(loss_carry))


func _log(w: GameWorld, kind: String, ticker: String, shares: int, price: float, fee: int,
		tax: int, amount: int, note: String) -> void:
	transactions.append({"day": w.calendar.day_index, "date": w.calendar.date_de(), "kind": kind,
			"ticker": ticker, "shares": shares, "price": price, "fee": fee, "tax": tax,
			"amount": amount, "note": note})
	if transactions.size() > MAX_TRANSACTIONS:
		transactions.remove_at(0)
