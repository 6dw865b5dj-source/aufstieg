class_name Industry
extends RefCounted
## Eine Branche mit einem Produktmarkt. Berechnet die Gesamtnachfrage und
## verteilt sie über ein Attraktivitätsmodell (Qualität, Marke, Preis, Reichweite)
## auf die Anbieter.

var id := ""
var name := ""
var unit := ""
var base_price := 1.0
var base_units_year := 0.0
var income_elast := 1.0
var cyclicality := 1.0
var price_elast := 1.0
var w_quality := 1.0
var w_brand := 1.0
var w_price := 2.0
var season: Array[float] = []
var cost_material := 0.5
var cost_personnel := 0.15
var cost_overhead := 0.1
var cost_marketing := 0.03
var cost_rnd := 0.02
var capital_intensity := 0.5
var beta := 1.0
var idio_vol := 0.25
var commodity := ""
var commodity_weight := 0.5
var inventory_months := 1.0
var revenue_per_employee := 200000.0
var entrant_pool: Array = []  ## [[name, ticker], ...]

var companies: Array[Company] = []
var avg_price := 1.0
var avg_marketing_rate := 0.03
var avg_rnd_rate := 0.02
var last_demand_units := 0.0  ## Monatsnachfrage des Gesamtmarkts
var hist_revenue: Array[int] = []  ## Monatsumsatz der Branche, letzte 24


func from_dict(d: Dictionary) -> void:
	id = d["id"]
	name = d["name"]
	unit = d["unit"]
	base_price = d["base_price"]
	base_units_year = float(d["market_revenue_eur"]) / base_price
	income_elast = d["income_elasticity"]
	cyclicality = d["cyclicality"]
	price_elast = d["price_elasticity"]
	var w: Dictionary = d["weights"]
	w_quality = w["quality"]
	w_brand = w["brand"]
	w_price = w["price"]
	var raw: Array = d["season"]
	var total := 0.0
	for v in raw:
		total += float(v)
	for v in raw:
		season.append(float(v) * 12.0 / total)
	var cs: Dictionary = d["costs"]
	cost_material = cs["material"]
	cost_personnel = cs["personnel"]
	cost_overhead = cs["overhead"]
	cost_marketing = cs["marketing"]
	cost_rnd = cs["rnd"]
	capital_intensity = d["capital_intensity"]
	beta = d["beta"]
	idio_vol = d["idio_vol"]
	commodity = d["commodity"]
	commodity_weight = d["commodity_weight"]
	inventory_months = d["inventory_months"]
	revenue_per_employee = d["revenue_per_employee"]
	entrant_pool = d["entrants"]
	avg_price = base_price
	avg_marketing_rate = cost_marketing
	avg_rnd_rate = cost_rnd
	last_demand_units = base_units_year / 12.0


## Kostenindex für Vorleistungen: Mischung aus Rohstoff und allgemeinem Preisniveau.
## Firmen kaufen Rohstoffe über Lieferverträge/Termingeschäfte ein, daher der geglättete Preis.
func material_index(macro: Macro) -> float:
	return commodity_weight * macro.commodity_contract_index(commodity) + (1.0 - commodity_weight) * macro.cpi


## Geplante EBIT-Marge der Branche bei Normalauslastung (Referenz für Markteintritte)
func base_margin() -> float:
	return 1.0 - cost_material - cost_personnel - cost_overhead - cost_marketing - cost_rnd \
			- capital_intensity * Company.DEPRECIATION_RATE


## Gesamtnachfrage in Einheiten für den Monat (1–12)
func market_demand(macro: Macro, month: int) -> float:
	var trend := pow(macro.real_trend, income_elast)
	var cyc := pow(maxf(0.5, 1.0 + macro.output_gap / 100.0), cyclicality)
	var real_price := avg_price / macro.cpi
	var price_effect := pow(maxf(real_price / base_price, 0.05), -price_elast)
	return base_units_year / 12.0 * trend * cyc * price_effect * season[month - 1]


## Attraktivität ohne Reichweite
func attractiveness(c: Company) -> float:
	return pow(maxf(c.quality, 1.0) / 50.0, w_quality) \
			* pow(maxf(c.brand, 1.0) / 50.0, w_brand) \
			* pow(maxf(c.price / avg_price, 0.05), -w_price)


## Kalibriert die Reichweite so, dass die Startmarktanteile genau getroffen werden.
func calibrate_reach(shares: Array[float]) -> void:
	var total_w := 0.0
	var wp := 0.0
	for i in companies.size():
		wp += companies[i].price * shares[i]
		total_w += shares[i]
	avg_price = wp / maxf(total_w, 1e-9)
	var reaches: Array[float] = []
	var sum_r := 0.0
	for i in companies.size():
		var r := shares[i] / attractiveness(companies[i])
		reaches.append(r)
		sum_r += r
	var mean_r := sum_r / companies.size()
	for i in companies.size():
		companies[i].reach = reaches[i] / mean_r
		companies[i].reach_base = companies[i].reach


## Reichweite eines Neueinsteigers so setzen, dass er den Zielanteil erreicht.
func calibrate_entrant(c: Company, share: float) -> void:
	var others := 0.0
	for o in companies:
		if o != c:
			others += attractiveness(o) * o.reach
	var r := 1.0
	if others > 0.0:
		r = share * others / ((1.0 - share) * attractiveness(c))
	c.reach = r
	c.reach_base = r


func update_aggregates() -> void:
	var tot := 0.0
	var mk := 0.0
	var rd := 0.0
	for c in companies:
		var w := float(c.revenue_ref())
		tot += w
		mk += c.marketing_rate * w
		rd += c.rnd_rate * w
	if tot > 0.0:
		avg_marketing_rate = mk / tot
		avg_rnd_rate = rd / tot


func _update_avg_price() -> void:
	var units := 0.0
	var value := 0.0
	for c in companies:
		var w := c.sold_units if c.sold_units > 0.0 else c.capacity * 0.5
		units += w
		value += w * c.price
	if units > 0.0:
		avg_price = value / units


## Verteilt die Monatsnachfrage auf die Anbieter und bucht deren Absatz.
func allocate_month(macro: Macro, month: int) -> void:
	if companies.is_empty():
		return
	_update_avg_price()
	var total_q := market_demand(macro, month)
	var n := companies.size()
	var attr: Array[float] = []
	var sum_a := 0.0
	for c in companies:
		var a := attractiveness(c) * c.reach
		attr.append(a)
		sum_a += a
	if sum_a <= 0.0:
		return
	var demand: Array[float] = []
	var sold: Array[float] = []
	var unmet := 0.0
	for i in n:
		var d := total_q * attr[i] / sum_a
		var s := minf(d, companies[i].inventory_units)
		demand.append(d)
		sold.append(s)
		unmet += d - s
	# Ausweichkäufe: 70 % der nicht bedienten Kunden kaufen bei anderen Anbietern
	var switch := unmet * 0.7
	if switch > 0.0:
		var spare_attr := 0.0
		for i in n:
			if companies[i].inventory_units - sold[i] > 0.0:
				spare_attr += attr[i]
		if spare_attr > 0.0:
			for i in n:
				var spare := companies[i].inventory_units - sold[i]
				if spare > 0.0:
					sold[i] += minf(switch * attr[i] / spare_attr, spare)
	var revenue := 0
	for i in n:
		companies[i].receive_sales(demand[i], sold[i])
		revenue += companies[i].m["revenue"]
	for c in companies:
		c.market_share = float(c.m["revenue"]) / float(maxi(revenue, 1))
	hist_revenue.append(revenue)
	if hist_revenue.size() > 24:
		hist_revenue.remove_at(0)
	last_demand_units = total_q


## Herfindahl-Index (0–10.000) nach Umsatzanteilen
func hhi() -> float:
	var h := 0.0
	for c in companies:
		h += pow(c.market_share * 100.0, 2.0)
	return h


## EBIT-Marge der Branche aus den letzten Jahresberichten
func margin_last_year() -> float:
	var rev := 0
	var ebit := 0
	for c in companies:
		if c.annual_reports.is_empty():
			continue
		var r: Dictionary = c.annual_reports[-1]
		rev += int(r["revenue"])
		ebit += int(r["ebit"])
	if rev <= 0:
		return base_margin()
	return float(ebit) / float(rev)
