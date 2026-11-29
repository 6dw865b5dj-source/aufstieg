class_name Business
extends RefCounted
## Ein Betrieb des Spielers (Kiosk, Onlineshop, Foodtruck, Reparaturservice, Café).
## Monatliche Simulation: Nachfrage aus Saison, Konjunktur, Preis, Qualität, Ruf und
## Marketing; begrenzt durch Öffnungszeiten und Arbeitsstunden. Geld in Cent.

const KINDS := ["minijob", "teilzeit", "vollzeit"]
const KIND_NAMES := {"minijob": "Minijob", "teilzeit": "Teilzeit", "vollzeit": "Vollzeit"}

var id := 0
var type := ""
var city := ""
var price_level := 1.0
var marketing := 0.0  ## Euro je Monat
var quality := 0.65  ## Ausstattung 0–1
var rep := 0.25  ## Bekanntheit und Ruf 0–1
var comp := 1.0  ## Wettbewerbslage (1 = normal)
var assets: Array = []  ## Anlagegüter [{"name", "cost", "book", "monthly"}] (Cent)
var stock := 0  ## Warenbestand (Cent)
var staff: Array = []  ## [{"id", "kind", "hours", "factor" (× Mindestlohn), "skill", "since"}]
var next_staff_id := 1
var owner_works := false
var auto_rehire := true  ## Kündigungen automatisch nachbesetzen
var target: Dictionary = {}  ## Sollstellen je Art
var founded_day := 0
var months := 0
var closure := 0.0  ## Anteil des laufenden Monats geschlossen
var hist_revenue := PackedFloat64Array()  ## Nettoumsatz je Monat (Euro)
var hist_profit := PackedFloat64Array()
var hist_customers := PackedFloat64Array()
var last: Dictionary = {}


static func td(cfg: Dictionary, t: String) -> Dictionary:
	return cfg["types"][t]


func def(cfg: Dictionary) -> Dictionary:
	return cfg["types"][type]


func title(cfg: Dictionary, city_name: String) -> String:
	return "%s %s (Nr. %d)" % [str(def(cfg)["name"]), city_name, id]


func equipment_book() -> int:
	var s := 0
	for a in assets:
		s += int(a["book"])
	return s


func staff_hours() -> float:
	var h := 0.0
	for e in staff:
		h += float(e["hours"])
	return h


static func min_wage(w: GameWorld, cfg: Dictionary, wage0: float) -> float:
	return float(cfg["min_wage"]) * w.macro.wage_index / wage0


## Monatliche Personalkosten inkl. Arbeitgeberanteil (Cent)
func wage_costs(w: GameWorld, cfg: Dictionary, wage0: float) -> int:
	var mw := min_wage(w, cfg, wage0)
	var s := 0.0
	for e in staff:
		var rate := float(cfg["minijob_employer_rate"]) if str(e["kind"]) == "minijob" else float(cfg["employer_rate"])
		s += float(e["hours"]) * mw * float(e["factor"]) * (1.0 + rate)
	return Money.c(s)


func profit_12m() -> float:
	var s := 0.0
	var n := hist_profit.size()
	for i in range(maxi(0, n - 12), n):
		s += hist_profit[i]
	return s


func revenue_12m() -> float:
	var s := 0.0
	var n := hist_revenue.size()
	for i in range(maxi(0, n - 12), n):
		s += hist_revenue[i]
	return s


## Monatsergebnis ohne Zustandsänderung. noise: Nachfrageschwankung (1 = keine)
func calc(w: GameWorld, cfg: Dictionary, month: int, owner_hours: float, ku: bool, wage0: float, noise: float = 1.0) -> Dictionary:
	var t := def(cfg)
	var c: Dictionary = cfg["cities"][city]
	var oh := owner_hours if owner_works else 0.0
	var sh := staff_hours()
	var hours := sh + oh
	var sk := float(cfg["owner_skill"]) * oh
	for e in staff:
		sk += float(e["skill"]) * float(e["hours"])
	var skill := sk / hours if hours > 0.0 else 0.0
	var q := 0.5 * quality + 0.5 * skill
	var season: Array = t["season"]
	var opening := float(t["opening_hours"]) * float(t["presence"])
	var coverage := 1.0 if opening <= 0.0 else minf(1.0, hours / opening)
	coverage *= 1.0 - closure
	if hours <= 0.0:
		coverage = 0.0
	var demand := float(t["base_customers"]) * (float(c["demand"]) if bool(t["local"]) else 1.0) * float(season[month - 1]) \
			* (1.0 + float(t["cyc"]) * 0.03 * w.macro.output_gap) * pow(price_level, -float(t["elasticity"])) \
			* (0.7 + 0.6 * q) * (0.5 + rep) * (1.0 + float(t["mkt_eff"]) * log(1.0 + marketing / float(t["mkt_ref"]))) \
			* comp * coverage * noise
	var capacity := hours * float(t["per_hour"]) * (0.6 + 0.5 * skill)
	var served := minf(demand, capacity)
	var cpi := w.macro.cpi
	var vat := float(t["vat"])
	var ticket := float(t["ticket"]) * cpi
	var gross := served * ticket * price_level
	var net := gross if ku else gross / (1.0 + vat)
	var cogs := served * ticket / (1.0 + vat) * float(t["cogs"])
	var extra := net * float(t["extra_var"])
	var rent := float(t["rent"]) * float(c["rent"]) * cpi
	var util := float(t["utilities"]) * cpi * (0.6 + 0.4 * coverage)
	var other := float(cfg["other_costs"]) * cpi
	var vat_in := cogs * vat + (extra + rent + util + marketing + other * 0.5) * 0.19
	var wages := Money.eur(wage_costs(w, cfg, wage0))
	var afa := 0
	for a in assets:
		afa += mini(int(a["monthly"]), int(a["book"]))
	var costs := cogs + extra + rent + util + marketing + other  # netto
	if ku:
		costs += vat_in  # Kleinunternehmer: keine Vorsteuer
	var profit := net - costs - wages - Money.eur(afa)
	return {"demand": demand, "capacity": capacity, "served": served, "coverage": coverage, "quality": q, "skill": skill,
			"hours": hours, "revenue": Money.c(net), "gross": Money.c(gross), "vat_out": 0 if ku else Money.c(gross - net),
			"vat_in": 0 if ku else Money.c(vat_in), "cogs": Money.c(cogs + extra + (cogs * vat + extra * 0.19 if ku else 0.0)),
			"wages": Money.c(wages), "rent": Money.c(rent + (rent * 0.19 if ku else 0.0)),
			"other": Money.c(util + marketing + other + ((util + marketing + other * 0.5) * 0.19 if ku else 0.0)),
			"afa": afa, "profit": Money.c(profit), "events": 0}


func rep_target(cfg: Dictionary, r: Dictionary) -> float:
	var t := def(cfg)
	var unserved := 0.0 if float(r["demand"]) <= 0.0 else 1.0 - float(r["served"]) / float(r["demand"])
	return clampf(0.2 + 0.8 * float(r["quality"]) - 0.6 * (price_level - 1.0) - 0.5 * unserved
			+ 0.1 * minf(1.0, marketing / (3.0 * float(t["mkt_ref"]))) - (0.3 if float(r["coverage"]) < 0.5 else 0.0), 0.0, 1.0)


## Monatsabschluss mit Zufall, Ereignissen und Zustandsänderung
func simulate(w: GameWorld, cfg: Dictionary, month: int, owner_hours: float, ku: bool, wage0: float, rng: SimRng, label: String) -> Dictionary:
	var r := calc(w, cfg, month, owner_hours, ku, wage0, exp(rng.normal(0.0, 0.06)))
	closure = 0.0
	var ev_cost := 0
	var ev_income := 0
	var cpi := w.macro.cpi
	for e in def(cfg)["events"]:
		match str(e):
			"einbruch":
				if rng.chance(0.004):
					var loss := Money.c(rng.range_f(1000.0, 2500.0) * cpi)
					ev_cost += loss
					w.post_news("spieler", "Einbruch in deinen Betrieb %s – Selbstbeteiligung und Schaden %s." % [label, Money.fmt(loss)], {"pause": true})
			"hygiene":
				if rng.chance(0.012):
					if float(r["quality"]) < 0.55:
						var fine := Money.c(rng.range_f(500.0, 3000.0) * cpi)
						ev_cost += fine
						closure = 0.25
						rep = maxf(0.0, rep - 0.1)
						w.post_news("spieler", "Hygienekontrolle bei %s: Mängel! Bußgeld %s und eine Woche Schließung im nächsten Monat. Modernisieren hilft." % [label, Money.fmt(fine)], {"pause": true})
					else:
						w.post_news("spieler", "Hygienekontrolle bei %s: ohne Beanstandung." % label)
			"defekt":
				if rng.chance(0.006):
					var d := Money.c(rng.range_f(1500.0, 7000.0) * cpi)
					ev_cost += d
					w.post_news("spieler", "Gerätedefekt bei %s: Reparatur %s." % [label, Money.fmt(d)], {"pause": true})
			"auftrag":
				if rng.chance(0.008):
					var a := Money.c(rng.range_f(2000.0, 6000.0) * cpi)
					ev_income += a
					w.post_news("spieler", "Großauftrag für %s: Ein Unternehmen lässt seine Geräte bei dir reparieren (+%s)." % [label, Money.fmt(a)])
			"retouren":
				if rng.chance(0.01):
					var rt := roundi(int(r["revenue"]) * rng.range_f(0.05, 0.12))
					ev_cost += rt
					w.post_news("spieler", "Retourenwelle bei %s: %s Umsatz gehen zurück." % [label, Money.fmt(rt)])
	if rng.chance(0.006):
		comp *= 0.88
		w.post_news("spieler", "In der Nähe von %s hat ein Konkurrent eröffnet." % label, {"pause": true})
	elif rng.chance(0.004):
		comp = minf(1.15, comp * 1.08)
		w.post_news("spieler", "Ein Konkurrent von %s hat geschlossen – mehr Kundschaft für dich." % label)
	if rng.chance(0.005):
		rep = minf(1.0, rep + 0.08)
		w.post_news("spieler", "Gute Bewertungen und ein Zeitungsartikel bringen %s neue Kundschaft." % label)
	comp += (1.0 - comp) * 0.01
	r["events"] = ev_income - ev_cost
	r["profit"] = int(r["profit"]) + ev_income - ev_cost
	# Zustand
	rep += 0.08 * (rep_target(cfg, r) - rep)
	quality = maxf(0.1, quality - 0.003)
	for a in assets:
		var m := mini(int(a["monthly"]), int(a["book"]))
		a["book"] = int(a["book"]) - m
	# Personal: Kündigungen (bei knappem Arbeitsmarkt häufiger)
	var quit_p := 0.02 + (0.015 if w.macro.unemployment < w.macro.nairu - 1.0 else 0.0)
	for e in staff.duplicate():
		if rng.chance(quit_p):
			staff.erase(e)
			w.post_news("spieler", "%s: Eine Kraft (%s) hat gekündigt." % [label, KIND_NAMES[e["kind"]]], {"pause": true})
	months += 1
	hist_revenue.append(Money.eur(int(r["revenue"])))
	hist_profit.append(Money.eur(int(r["profit"])))
	hist_customers.append(float(r["served"]))
	last = r
	return r


## Personalvorschlag für Öffnungszeiten und erwartete Kundschaft
static func staff_plan(cfg: Dictionary, t: Dictionary, owner_hours: float, customers: float) -> Array[String]:
	var need := maxf(float(t["opening_hours"]) * float(t["presence"]), customers / (float(t["per_hour"]) * 1.0)) - owner_hours
	var out: Array[String] = []
	var hrs: Dictionary = cfg["hours"]
	while need >= 150.0 and out.size() < 12:
		out.append("vollzeit")
		need -= float(hrs["vollzeit"])
	if need >= 60.0:
		out.append("teilzeit")
		need -= float(hrs["teilzeit"])
	while need > 10.0 and out.size() < 14:
		out.append("minijob")
		need -= float(hrs["minijob"])
	return out


func add_staff(cfg: Dictionary, kind: String, factor: float, skill: float, day: int) -> Dictionary:
	var e := {"id": next_staff_id, "kind": kind, "hours": float(cfg["hours"][kind]), "factor": factor, "skill": skill, "since": day}
	next_staff_id += 1
	staff.append(e)
	return e
