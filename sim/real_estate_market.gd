class_name RealEstateMarket
extends RefCounted
## Immobilienmarkt: Preise und Mieten je Stadt, Objektangebote und Bauzinsen.
## Fairer Preis je m² = Marktmiete · 12 / Bruttorendite; die Rendite steigt mit dem
## 10-jährigen Staatsanleihezins. Der tatsächliche Preis folgt träge (Anpassung und
## Schwung) und kann in seltenen Blasen über das Ziel hinausschießen. Monatlich.

const ADJUST := 0.035  ## Anpassung an den fairen Preis je Monat
const MOMENTUM := 0.6  ## Schwung: Anteil der Vormonatsänderung
const NOISE := 0.004
const BUBBLE_P := 0.0015  ## Beginn einer Preisblase je Stadt und Monat
const BUBBLE_DRIFT := 0.006
const MORTGAGE_SPREAD := 1.0  ## Aufschlag Baufinanzierung auf Staatsanleihen
const BINDINGS: Array[int] = [5, 10, 15, 20]
const TILGUNG: Array[float] = [1.0, 2.0, 3.0, 4.0]

var rng: SimRng
var cfg: Dictionary = {}
var types: Dictionary = {}
var cities: Dictionary = {}  ## id -> Stadtzustand (Dictionary)
var city_ids: Array[String] = []
var listings: Array[Property] = []
var next_id := 1
var hist_days := PackedInt32Array()
var events: Array[Dictionary] = []
var _wage0 := 1.0
var _months := 0


func setup(w: GameWorld) -> void:
	rng = SimRng.new(w.world_seed * 53 + 11)
	cfg = GameWorld._load("res://data/real_estate.json")
	types = cfg["types"]
	_wage0 = w.macro.wage_index
	for cd in cfg["cities"]:
		var d: Dictionary = cd
		var c := d.duplicate()
		c["market_rent"] = float(d["rent_m2"])
		c["mietspiegel"] = float(d["rent_m2"]) * 0.9
		c["fair_yield"] = float(d["gross_yield"])
		c["price"] = float(d["rent_m2"]) * 12.0 / (float(d["gross_yield"]) / 100.0)
		c["prev_log"] = log(float(c["price"]))
		c["bubble"] = 0
		c["price_hist"] = PackedFloat64Array([c["price"]])
		c["rent_hist"] = PackedFloat64Array([c["market_rent"]])
		c["year_start_price"] = c["price"]
		c["year_start_rent"] = c["market_rent"]
		cities[d["id"]] = c
		city_ids.append(str(d["id"]))
	hist_days.append(w.calendar.day_index)
	for i in int(cfg["listings_target"]):
		listings.append(_new_listing(w))


func city(id: String) -> Dictionary:
	return cities[id]


func city_name(id: String) -> String:
	return str(cities[id]["name"])


func r10(w: GameWorld) -> float:
	return w.markets.gov_yield(10.0, w.macro)


## Bauzins in Prozent für Zinsbindung, Beleihungsauslauf (Darlehen/Kaufpreis) und Bonität
func mortgage_rate(w: GameWorld, years: int, ltv: float, score: float) -> float:
	var r := w.markets.gov_yield(float(years), w.macro) + MORTGAGE_SPREAD
	if ltv > 1.0:
		r += 1.0
	elif ltv > 0.9:
		r += 0.6
	elif ltv > 0.8:
		r += 0.3
	elif ltv > 0.6:
		r += 0.1
	r += maxf(0.0, 85.0 - score) * 0.04
	return snappedf(maxf(r, 0.5), 0.01)


func vacancy(id: String, kind: String, w: GameWorld) -> float:
	var v := float(cities[id]["vacancy"]) + 0.004 * maxf(0.0, -w.macro.output_gap)
	return v * (2.5 if kind == "gewerbe" else 1.0)


## Marktwert eines Objekts (Cent)
func value_of(p: Property) -> int:
	var c: Dictionary = cities[p.city]
	var t: Dictionary = types[p.type]
	var cf := 0.75 + 0.385 * p.condition
	return Money.c(p.size * float(c["price"]) * float(t["price_mult"]) * cf * Property.ENERGY_VALUE[p.energy])


## Marktmiete bei Neuvermietung je m² (ohne Mietpreisbremse)
func market_rent_m2(p: Property) -> float:
	var c: Dictionary = cities[p.city]
	var t: Dictionary = types[p.type]
	var q := 0.85 + 0.25 * p.condition + (3 - p.energy) * 0.01
	return float(c["market_rent"]) * float(t["rent_mult"]) * q


## Ortsübliche Vergleichsmiete (Mietspiegel) für das Objekt je m²
func mietspiegel_m2(p: Property) -> float:
	var c: Dictionary = cities[p.city]
	return market_rent_m2(p) * float(c["mietspiegel"]) / float(c["market_rent"])


## Höchstmiete bei Neuvermietung: Mietpreisbremse (110 % Mietspiegel) in angespannten Märkten
func max_new_rent_m2(p: Property) -> float:
	var m := market_rent_m2(p) * p.rent_level
	if bool(cities[p.city]["tight"]) and p.type != "gewerbe" and p.year_built < 2014:
		m = minf(m, mietspiegel_m2(p) * 1.1)
	return m


## Bruttomietrendite eines Objekts zum Preis price (Ist-Miete, Leerstand zur Marktmiete)
func gross_yield(p: Property, price: int) -> float:
	var annual := (p.rent_m2 * p.occupied + market_rent_m2(p) * p.vacant_units()) * p.unit_size() * 12.0
	return annual / maxf(Money.eur(price), 1.0) * 100.0


func price_change_1y(id: String) -> float:
	var h: PackedFloat64Array = cities[id]["price_hist"]
	if h.size() < 13:
		return 0.0
	return (h[h.size() - 1] / h[h.size() - 13] - 1.0) * 100.0


## Häuserpreisindex (Mittel der Städte, Start = 100)
func national_index() -> float:
	var s := 0.0
	for id in city_ids:
		var h: PackedFloat64Array = cities[id]["price_hist"]
		s += h[h.size() - 1] / h[0]
	return s / city_ids.size() * 100.0


func listing(id: int) -> Property:
	for p in listings:
		if p.id == id:
			return p
	return null


func update_month(w: GameWorld) -> void:
	_months += 1
	var years := _months / 12.0
	var wage := w.macro.wage_index / _wage0
	var ry := r10(w)
	var sens := float(cfg["yield_rate_sensitivity"])
	var ref := float(cfg["r10_ref"])
	for id in city_ids:
		var c: Dictionary = cities[id]
		# Mieten folgen Löhnen und Bevölkerung, leicht konjunkturabhängig
		var mr := float(c["rent_m2"]) * wage * exp(float(c["pop_growth"]) / 100.0 * years) \
				* (1.0 + 0.004 * w.macro.output_gap) * exp(rng.normal(0.0, 0.003))
		c["market_rent"] = float(c["market_rent"]) * 0.7 + mr * 0.3
		c["mietspiegel"] = float(c["mietspiegel"]) + (float(c["market_rent"]) - float(c["mietspiegel"])) / 48.0
		var fy := maxf(1.5, float(c["gross_yield"]) + sens * (ry - ref))
		c["fair_yield"] = fy
		var fair := float(c["market_rent"]) * 12.0 / (fy / 100.0)
		var lp := log(float(c["price"]))
		var mom := lp - float(c["prev_log"])
		var drift := 0.0
		if int(c["bubble"]) > 0:
			c["bubble"] = int(c["bubble"]) - 1
			drift = BUBBLE_DRIFT
		elif rng.chance(BUBBLE_P * (2.0 if ry < ref else 1.0)):
			c["bubble"] = rng.range_i(24, 48)
		var nl := lp + ADJUST * (log(fair) - lp) + MOMENTUM * mom + drift + rng.normal(0.0, NOISE)
		c["prev_log"] = lp
		c["price"] = exp(nl)
		var ph: PackedFloat64Array = c["price_hist"]
		ph.append(c["price"])
		c["price_hist"] = ph
		var rh: PackedFloat64Array = c["rent_hist"]
		rh.append(c["market_rent"])
		c["rent_hist"] = rh
	hist_days.append(w.calendar.day_index)
	if w.calendar.month == 1:
		_year_report(w)
	_refresh_listings(w)


func _year_report(w: GameWorld) -> void:
	var dp := 0.0
	var dr := 0.0
	for id in city_ids:
		var c: Dictionary = cities[id]
		dp += float(c["price"]) / float(c["year_start_price"]) - 1.0
		dr += float(c["market_rent"]) / float(c["year_start_rent"]) - 1.0
		var g := float(c["price"]) / float(c["year_start_price"]) - 1.0
		if g > 0.1:
			events.append({"text": "Immobilienpreise in %s steigen binnen eines Jahres um %s – Fachleute warnen vor einer Blase." % [
					c["name"], Money.pct(g * 100.0, 1)]})
		elif g < -0.06:
			events.append({"text": "Immobilienpreise in %s fallen binnen eines Jahres um %s." % [c["name"], Money.pct(-g * 100.0, 1)]})
		c["year_start_price"] = c["price"]
		c["year_start_rent"] = c["market_rent"]
	var n := city_ids.size()
	events.append({"text": "Immobilienmarkt %d: Preise %s, Neuvertragsmieten %s. Bauzins 10 Jahre: %s." % [
			w.calendar.year - 1, Money.signed_pct(dp / n * 100.0, 1), Money.signed_pct(dr / n * 100.0, 1),
			Money.pct(mortgage_rate(w, 10, 0.8, 85.0))]})


func _refresh_listings(w: GameWorld) -> void:
	var today := w.calendar.day_index
	var keep: Array[Property] = []
	for p in listings:
		if p.listed_until > today:
			keep.append(p)
	listings = keep
	var target := int(cfg["listings_target"])
	var add := rng.range_i(2, 5)
	while listings.size() < target and add > 0:
		listings.append(_new_listing(w))
		add -= 1


## Kauf durch den Spieler: Objekt verlässt den Markt
func remove_listing(p: Property) -> void:
	listings.erase(p)


func _new_listing(w: GameWorld) -> Property:
	var p := Property.new()
	p.id = next_id
	next_id += 1
	var roll := rng.uniform()
	var acc := 0.0
	for k in types.keys():
		acc += float(types[k]["weight"])
		if roll < acc:
			p.type = str(k)
			break
	var t: Dictionary = types[p.type]
	# Großstädte haben mehr Angebot
	var cw: Array[float] = [0.34, 0.22, 0.26, 0.18]
	var r2 := rng.uniform()
	var a2 := 0.0
	p.city = city_ids[city_ids.size() - 1]
	for i in city_ids.size():
		a2 += cw[i]
		if r2 < a2:
			p.city = city_ids[i]
			break
	var sz: Array = t["size"]
	p.size = roundf(rng.range_f(float(sz[0]), float(sz[1])))
	p.units = 1 if int(t["unit_m2"]) == 0 else maxi(1, roundi(p.size / float(t["unit_m2"])))
	var yr := w.calendar.year
	var ar := rng.uniform()
	if ar < 0.08:
		p.year_built = yr - rng.range_i(0, 2)
	elif ar < 0.25:
		p.year_built = rng.range_i(1890, 1949)
	elif ar < 0.6:
		p.year_built = rng.range_i(1950, 1979)
	else:
		p.year_built = rng.range_i(1980, yr - 3)
	var age := p.age(yr)
	var renovated := rng.chance(0.35) and age > 25
	p.condition = clampf(1.0 - age * 0.009 + rng.normal(0.0, 0.12) + (0.3 if renovated else 0.0), 0.15, 0.99)
	if age <= 2:
		p.condition = 0.98
	var e := 0
	if p.year_built >= 2016:
		e = rng.range_i(0, 1)
	elif p.year_built >= 2002:
		e = rng.range_i(1, 2)
	elif p.year_built >= 1978:
		e = rng.range_i(3, 4)
	elif p.year_built >= 1950:
		e = rng.range_i(4, 6)
	else:
		e = rng.range_i(5, 7)
	if renovated:
		e = maxi(1, e - 2)
	p.energy = e
	# Mieter
	if p.type == "wohnung":
		p.occupied = 0 if rng.chance(0.35) else 1
	elif p.type == "mfh":
		p.occupied = maxi(0, p.units - (1 if rng.chance(0.4) else 0) - (1 if rng.chance(0.1) else 0))
	else:
		p.occupied = 0
		for i in p.units:
			if rng.chance(0.75):
				p.occupied += 1
	if age <= 2:
		p.occupied = 0
	if p.occupied > 0:
		p.rent_m2 = snappedf(mietspiegel_m2(p) * rng.range_f(0.82, 1.05), 0.01)
		if p.type == "gewerbe":
			p.rent_m2 = snappedf(market_rent_m2(p) * rng.range_f(0.85, 1.05), 0.01)
	p.last_rent_change = w.calendar.day_index - rng.range_i(30, 1500)
	p.note_rent(p.last_rent_change)
	# Preis
	var v := value_of(p)
	var f := rng.normal(0.04, 0.05)
	if rng.chance(0.06):
		f = rng.range_f(-0.2, -0.1)  # Notverkauf, Erbengemeinschaft …
	p.ask = roundi(v * (1.0 + f) / 100000.0) * 100000  # auf 1.000 € gerundet
	p.reserve = roundi(p.ask * rng.range_f(0.9, 0.99))
	var mk: Array = t["makler"]
	p.makler_pct = float(rng.pick(mk))
	p.listed_until = w.calendar.day_index + rng.range_i(30, 180)
	return p


## Kaufnebenkosten (Cent): Grunderwerbsteuer, Notar und Grundbuch, Makler
func purchase_costs(p: Property, price: int) -> Dictionary:
	var c: Dictionary = cities[p.city]
	var grest := roundi(price * float(c["grest_pct"]) / 100.0)
	var notar := roundi(price * float(cfg["notary_pct"]) / 100.0)
	var makler := roundi(price * p.makler_pct / 100.0)
	return {"grest": grest, "notar": notar, "makler": makler, "total": grest + notar + makler}


func dispose() -> void:
	listings.clear()
	cities.clear()
