class_name BondInstrument
extends Instrument
## Anleihe mit jährlichem Kupon. Preis = Barwert der Zahlungen (Dirty Price) je 100 € Nennwert,
## abgezinst mit Staatsrendite der Restlaufzeit plus Risikoaufschlag des Emittenten.
## Stückzinsen sind im Preis enthalten (Clean Price + Stückzinsen).

const YEAR := 365.25

var issuer: Company = null  ## null = Staat
var coupon := 3.0  ## Prozent p. a.
var issue_day := 0
var maturity_day := 0
var next_coupon_day := 0
var coupon_n := 1  ## Nummer des nächsten Kupons (Termine exakt ab Emission, ohne Rundungsdrift)
var ytm := 3.0
var credit_spread := 0.0
var defaulted := false
var default_day := -1
var recovery := 0.35


func _init() -> void:
	kind = "anleihe"
	tax_class = TaxClass.SONSTIGE
	unit_label = "Stück à 100 € Nennwert"


func setup(p_issuer: Company, p_coupon: float, day: int, years: int) -> void:
	issuer = p_issuer
	coupon = p_coupon
	issue_day = day
	maturity_day = day + roundi(years * YEAR)
	coupon_n = 1
	next_coupon_day = coupon_date(1)
	collateral_rate = 0.8 if issuer == null else 0.6


func half_spread() -> float:
	if defaulted:
		return 0.02
	return 0.0005 if issuer == null else 0.002


func daily_vol() -> float:
	return 0.003


func adv() -> float:
	return 2e7 if issuer == null else 3e6


func coupon_date(n: int) -> int:
	return issue_day + roundi(n * YEAR)


## Nach Zahlung eines Kupons auf den nächsten Termin weiterschalten
func advance_coupon() -> void:
	coupon_n += 1
	next_coupon_day = coupon_date(coupon_n)


func years_left(day: int) -> float:
	return maxf(0.0, (maturity_day - day) / YEAR)


func accrued(day: int) -> float:
	var last := coupon_date(coupon_n - 1)
	return coupon * clampf(float(day - last) / float(next_coupon_day - last), 0.0, 1.0)


func clean_price(day: int) -> float:
	return price - accrued(day)


## Barwert aller ausstehenden Zahlungen bei Rendite y (Prozent)
func present_value(day: int, y: float) -> float:
	var q := 1.0 + y / 100.0
	var pv := 0.0
	var n := coupon_n
	var cd := next_coupon_day
	while cd <= maturity_day + 5:
		var t := maxf((cd - day) / YEAR, 0.0)
		pv += coupon / pow(q, t)
		n += 1
		cd = coupon_date(n)
	var tm := maxf((maturity_day - day) / YEAR, 0.0)
	pv += 100.0 / pow(q, tm)
	return pv


## Im Kursverlauf wird wie üblich der Clean-Kurs (ohne Stückzinsen) gezeigt
func push_close(day: int) -> void:
	closes.append(price - accrued(day))
	close_days.append(day)
	prev_close = price


func reprice(day: int, gov_yield: float) -> void:
	if defaulted:
		return
	if issuer != null:
		credit_spread = 0.4 + 0.5 * issuer.credit_spread()
	ytm = gov_yield + credit_spread
	price = present_value(day, ytm)


func info(w: GameWorld) -> Array:
	var day := w.calendar.day_index
	var out := [
		["Emittent", "Republik %s" % w.country.name if issuer == null else issuer.name],
		["Kupon", Money.pct(coupon, 3) + " jährlich"],
		["Fälligkeit", SimCalendar.date_str(maturity_day) + " (%s Jahre)" % Money.num(years_left(day), 1)],
		["Kurs (clean)", Money.num(clean_price(day), 2) + " %"],
		["Stückzinsen", Money.num(accrued(day), 2) + " € je Stück"],
		["Rendite bis Fälligkeit", "Ausfall" if defaulted else Money.pct(ytm)],
		["Risikoaufschlag", "–" if issuer == null else Money.pct(credit_spread)],
		["Nächster Kupon", SimCalendar.date_str(next_coupon_day)],
		["Steuer", "Zinsen und Kursgewinne: Abgeltungssteuer"],
		["Beleihungswert", Money.pct(collateral_rate * 100.0, 0)],
	]
	if defaulted:
		out.append(["Status", "Zahlungsausfall – Rückzahlung voraussichtlich %s %%" % Money.num(recovery * 100.0, 0)])
	return out
