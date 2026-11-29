class_name Company
extends RefCounted
## Ein Unternehmen (KI oder später Spieler) mit vollständiger doppelter Buchführung:
## GuV, Bilanz, Steuern mit Verlustvortrag, Kredite und Dividenden.
## Geldbeträge in Cent (int), Mengen und Stückpreise als float in Euro.
##
## Bilanzgleichung (wird monatlich geprüft):
##   Kasse + Vorräte + Sachanlagen = Kredite + Steuerschuld + Gezeichnetes Kapital + Gewinnrücklagen

const NORMAL_UTILIZATION := 0.85
const DEPRECIATION_RATE := 0.10  ## p. a., degressiv auf den Restbuchwert
const BUILD_MONTHS := 6
const SEVERANCE_MONTHS := 3.0
const NATURAL_ATTRITION := 0.02  ## Abgänge je Quartal ohne Abfindung
const PNL_KEYS: Array[String] = ["revenue", "cogs", "personnel", "overhead", "marketing",
		"rnd", "other", "depreciation", "interest", "fin_income", "tax"]

var id := 0
var name := ""
var ticker := ""
var industry: Industry
var strategy := ""
var strat: Dictionary = {}
var mgmt := 0.5  ## verdeckte Managementqualität 0–1
var active := true
var founded_month := 0
var insolvency_month := -1

# Markt
var price := 0.0
var quality := 50.0
var brand := 50.0
var reach := 1.0
var reach_base := 1.0
var market_share := 0.0
var capacity := 0.0  ## Einheiten pro Monat
var cap0 := 1.0
var pending: Array[Dictionary] = []  ## {"units", "ready"}
var inventory_units := 0.0
var inventory_value := 0

# Kostenstruktur (Basiswerte bei Index 1,0)
var material_unit_base := 0.0
var upe := 1.0  ## Einheiten je Mitarbeiter und Monat
var wage_base := 0.0  ## Monatsbrutto inkl. Arbeitgeberanteil
var overhead_base := 0.0
var cap_cost_unit := 0.0  ## Anlagekosten je Einheit Monatskapazität
var employees := 0
var marketing_rate := 0.0
var rnd_rate := 0.0
var markup := 0.2
var markup_target := 0.2

# Bilanz (Cent)
var cash := 0
var ppe := 0
var debt := 0
var tax_payable := 0
var share_capital := 0
var retained := 0
var loss_carryforward := 0
var shares_outstanding := 1
var credit_climate := 1.0  ## von der Welt gesetzt (Konjunktur)
var covenant_breach_months := 0

# Laufende Perioden
var m: Dictionary = {}
var q: Dictionary = {}
var y: Dictionary = {}
var produced_units := 0.0
var demand_units := 0.0
var sold_units := 0.0
var last_demand_units := 0.0
var last_demand_month := 12

var hist_revenue: Array[int] = []
var hist_ebitda: Array[int] = []
var hist_util: Array[float] = []
var hist_demand: Array[float] = []
var quarter_reports: Array[Dictionary] = []
var annual_reports: Array[Dictionary] = []


func _init() -> void:
	m = _empty_pnl()
	q = _empty_pnl()
	y = _empty_pnl()


static func _empty_pnl() -> Dictionary:
	var d := {}
	for k in PNL_KEYS:
		d[k] = 0
	return d


# ---------------------------------------------------------------- Aufbau

func setup(p_industry: Industry, p_strategy: String, p_strat: Dictionary, p_mgmt: float,
		share: float, market_units_year: float, ref_price: float, leverage: float,
		macro: Macro, month_index: int) -> void:
	industry = p_industry
	strategy = p_strategy
	strat = p_strat
	mgmt = p_mgmt
	founded_month = month_index
	var bp := industry.base_price
	var units_year := share * market_units_year
	price = ref_price * float(strat["price_factor"])
	quality = strat["quality"]
	brand = strat["brand"]
	capacity = units_year / 12.0 / NORMAL_UTILIZATION
	cap0 = capacity
	material_unit_base = bp * industry.cost_material * float(strat["efficiency"])
	upe = industry.revenue_per_employee / bp / 12.0
	wage_base = industry.revenue_per_employee * industry.cost_personnel / 12.0
	employees = maxi(1, roundi(capacity * NORMAL_UTILIZATION / (upe * macro.productivity_index)))
	overhead_base = units_year * bp * industry.cost_overhead / 12.0
	cap_cost_unit = industry.capital_intensity * bp * 12.0 * NORMAL_UTILIZATION
	marketing_rate = industry.cost_marketing * float(strat["marketing_mult"])
	rnd_rate = industry.cost_rnd * float(strat["rnd_mult"])

	ppe = Money.c(capacity * cap_cost_unit * macro.cpi)
	inventory_units = units_year / 12.0 * industry.inventory_months
	inventory_value = Money.c(inventory_units * material_unit(macro))
	var monthly_rev := units_year / 12.0 * price
	cash = Money.c(monthly_rev * 1.5)
	debt = Money.c(Money.eur(ppe) * leverage)
	var equity_start := cash + inventory_value + ppe - debt
	share_capital = maxi(Money.c(50000.0), equity_start / 10)
	retained = equity_start - share_capital

	markup = price / unit_cost_normal(macro) - 1.0
	markup_target = markup
	last_demand_units = units_year / 12.0
	hist_revenue.append(Money.c(monthly_rev))
	hist_demand.append(last_demand_units)
	hist_util.append(NORMAL_UTILIZATION)


# ---------------------------------------------------------------- Kennzahlen

func material_unit(macro: Macro) -> float:
	return material_unit_base * industry.material_index(macro)


func wage_month(macro: Macro) -> float:
	return wage_base * macro.wage_index


func overhead_month(macro: Macro) -> float:
	return overhead_base * macro.cpi * pow(maxf(capacity / cap0, 0.05), 0.6)


## Stückkosten bei Normalauslastung (Basis der Preissetzung)
func unit_cost_normal(macro: Macro) -> float:
	var normal_units := maxf(capacity * NORMAL_UTILIZATION, 1.0)
	var fixed := employees * wage_month(macro) + overhead_month(macro) \
			+ Money.eur(ppe) * DEPRECIATION_RATE / 12.0
	return material_unit(macro) + fixed / normal_units


func equity() -> int:
	return share_capital + retained


func balance_error() -> int:
	return cash + inventory_value + ppe - debt - tax_payable - equity()


func pending_units() -> float:
	var u := 0.0
	for p in pending:
		u += float(p["units"])
	return u


## Durchschnittlicher Monatsumsatz der letzten 3 Monate (Cent)
func revenue_ref() -> int:
	var n := mini(3, hist_revenue.size())
	if n == 0:
		return 0
	var s := 0
	for i in range(hist_revenue.size() - n, hist_revenue.size()):
		s += hist_revenue[i]
	return s / n


func min_cash() -> int:
	return maxi(revenue_ref(), Money.c(10000.0))


func ebitda_ttm() -> int:
	var n := mini(12, hist_ebitda.size())
	if n == 0:
		return roundi(revenue_ref() * 12.0 * 0.08)
	var s := 0
	for i in range(hist_ebitda.size() - n, hist_ebitda.size()):
		s += hist_ebitda[i]
	return roundi(s * 12.0 / n)


## Kreditrahmen der Hausbanken. credit_climate < 1 im Abschwung (Kreditklemme).
func credit_limit() -> int:
	var collateral := roundi((ppe + inventory_value) * 0.6 * credit_climate)
	var e := ebitda_ttm()
	if e <= 0:
		return roundi((ppe + inventory_value) * 0.25 * credit_climate)
	return mini(roundi(e * 3.5 * credit_climate), collateral)


func credit_headroom() -> int:
	return maxi(0, credit_limit() - debt)


## Zinsaufschlag über dem Leitzins in Prozentpunkten
func credit_spread() -> float:
	var e := ebitda_ttm()
	if e <= 0:
		return 8.0
	var lev := float(debt) / float(e)
	return 1.5 + clampf(2.0 * (lev - 1.5), 0.0, 6.0)


func leverage() -> float:
	var e := ebitda_ttm()
	if e <= 0:
		return 99.0 if debt > 0 else 0.0
	return float(debt) / float(e)


func avg_util(months: int = 3) -> float:
	var n := mini(months, hist_util.size())
	if n == 0:
		return NORMAL_UTILIZATION
	var s := 0.0
	for i in range(hist_util.size() - n, hist_util.size()):
		s += hist_util[i]
	return s / n


func avg_demand(months: int = 3, offset: int = 0) -> float:
	var end := hist_demand.size() - offset
	var n := mini(months, end)
	if n <= 0:
		return 0.0
	var s := 0.0
	for i in range(end - n, end):
		s += hist_demand[i]
	return s / n


## Erwarteter Jahresüberschuss bei Normalauslastung (für die Erstbewertung)
func estimate_annual_net_income(macro: Macro, country: Country) -> float:
	var units := capacity * 12.0 * NORMAL_UTILIZATION
	var rev := units * price
	var cost := units * material_unit(macro) + employees * wage_month(macro) * 12.0 \
			+ overhead_month(macro) * 12.0 + rev * (marketing_rate + rnd_rate) \
			+ Money.eur(ppe) * DEPRECIATION_RATE \
			+ Money.eur(debt) * (macro.policy_rate + credit_spread()) / 100.0
	var ebt := rev - cost
	if ebt <= 0.0:
		return ebt
	return ebt * (1.0 - country.corporate_tax_total())


# ---------------------------------------------------------------- Buchungen

func _income(key: String, amount: int) -> void:
	m[key] = int(m[key]) + amount
	q[key] = int(q[key]) + amount
	y[key] = int(y[key]) + amount
	retained += amount


func _expense(key: String, amount: int) -> void:
	m[key] = int(m[key]) + amount
	q[key] = int(q[key]) + amount
	y[key] = int(y[key]) + amount
	retained -= amount


static func pnl_ebitda(d: Dictionary) -> int:
	return int(d["revenue"]) - int(d["cogs"]) - int(d["personnel"]) - int(d["overhead"]) \
			- int(d["marketing"]) - int(d["rnd"]) - int(d["other"])


static func pnl_ebit(d: Dictionary) -> int:
	return pnl_ebitda(d) - int(d["depreciation"])


static func pnl_ebt(d: Dictionary) -> int:
	return pnl_ebit(d) - int(d["interest"]) + int(d["fin_income"])


static func pnl_net(d: Dictionary) -> int:
	return pnl_ebt(d) - int(d["tax"])


# ---------------------------------------------------------------- Monatsablauf

## Produktion planen und Material einkaufen (vor dem Verkauf)
func plan_production(macro: Macro, month: int) -> void:
	var s := industry.season
	var forecast := last_demand_units * s[month - 1] / s[last_demand_month - 1]
	var target_inv := forecast * industry.inventory_months
	var prod := clampf(forecast + target_inv - inventory_units, 0.0, capacity)
	var cost := Money.c(prod * material_unit(macro))
	cash -= cost
	inventory_value += cost
	inventory_units += prod
	produced_units = prod


## Absatz verbuchen (von der Branche aufgerufen)
func receive_sales(p_demand: float, p_sold: float) -> void:
	demand_units = p_demand
	var sold := minf(p_sold, inventory_units)
	sold_units = sold
	var revenue := Money.c(sold * price)
	var cogs := 0
	if inventory_units > 0.0:
		cogs = roundi(float(inventory_value) * sold / inventory_units)
	inventory_units -= sold
	if inventory_units <= 1e-6:
		inventory_units = 0.0
		cogs = inventory_value
	inventory_value -= cogs
	cash += revenue
	_income("revenue", revenue)
	_expense("cogs", cogs)


## Monatsabschluss. Gibt true zurück, wenn das Unternehmen zahlungsunfähig ist.
func close_month(macro: Macro, month_index: int, month: int) -> bool:
	var rev_ref := revenue_ref()
	if int(m["revenue"]) > 0:
		rev_ref = (rev_ref * 2 + int(m["revenue"])) / 3
	var personnel := Money.c(employees * wage_month(macro))
	var overhead := Money.c(overhead_month(macro))
	var marketing := roundi(rev_ref * marketing_rate)
	var rnd := roundi(rev_ref * rnd_rate)
	cash -= personnel + overhead + marketing + rnd
	_expense("personnel", personnel)
	_expense("overhead", overhead)
	_expense("marketing", marketing)
	_expense("rnd", rnd)

	var dep := roundi(ppe * DEPRECIATION_RATE / 12.0)
	ppe -= dep
	_expense("depreciation", dep)

	var interest := roundi(debt * (macro.policy_rate + credit_spread()) / 100.0 / 12.0)
	cash -= interest
	_expense("interest", interest)
	# Guthabenzinsen auf Kasse (Tagesgeld knapp unter Leitzins)
	if cash > 0:
		var fin := roundi(cash * maxf(0.0, macro.policy_rate - 0.5) / 100.0 / 12.0)
		cash += fin
		_income("fin_income", fin)

	# Fertiggestellte Kapazitätserweiterungen
	var still: Array[Dictionary] = []
	var arrived := false
	for p in pending:
		if int(p["ready"]) <= month_index:
			capacity += float(p["units"])
			arrived = true
		else:
			still.append(p)
	pending = still
	if arrived:
		adjust_employees(macro)

	# Erhaltungsinvestitionen: Anlagen auf Wiederbeschaffungswert halten
	var target_ppe := Money.c((capacity + pending_units()) * cap_cost_unit * macro.cpi)
	var need := maxi(0, target_ppe - ppe)
	var afford := maxi(0, cash + credit_headroom() - min_cash() / 2)
	var capex := mini(need, afford)
	cash -= capex
	ppe += capex
	if ppe < roundi(target_ppe * 0.85):
		capacity *= 0.995  # Substanzverzehr ohne Investitionen

	manage_liquidity()
	# Kreditauflagen (Covenants): deutlich überzogene Linien werden schrittweise fällig gestellt
	var limit := credit_limit()
	if debt > roundi(limit * 1.3):
		var call := mini(debt - limit, roundi(debt * 0.03))
		cash -= call
		debt -= call
		covenant_breach_months += 1
	else:
		covenant_breach_months = 0
	_update_market_position()

	# Historie
	_push_int(hist_revenue, int(m["revenue"]))
	_push_int(hist_ebitda, pnl_ebitda(m))
	_push_float(hist_util, produced_units / maxf(capacity, 1.0))
	_push_float(hist_demand, demand_units)
	last_demand_units = demand_units
	last_demand_month = month
	m = _empty_pnl()
	return cash < 0


## Kreditlinie ziehen bei Kassenknappheit, Überschüsse zur Tilgung nutzen
func manage_liquidity() -> void:
	var mc := min_cash()
	if cash < mc:
		var want := mc + mc / 2 - cash
		var b := mini(want, credit_headroom())
		if b > 0:
			cash += b
			debt += b
	elif cash > 3 * mc and debt > 0:
		var r := mini(debt, cash - 2 * mc)
		cash -= r
		debt -= r


func _update_market_position() -> void:
	var avg_r := maxf(industry.avg_rnd_rate, 1e-4)
	var avg_m := maxf(industry.avg_marketing_rate, 1e-4)
	var q_target := clampf(50.0 * pow(rnd_rate / avg_r, 0.4) * (0.85 + 0.3 * mgmt), 5.0, 100.0)
	quality += (q_target - quality) * 0.02
	var b_target := clampf(50.0 * pow(marketing_rate / avg_m, 0.5), 5.0, 100.0)
	brand += (b_target - brand) * 0.03
	# Reichweite wächst nur unterproportional mit der Kapazität (sonst Rückkopplung)
	var r_target := reach_base * pow(maxf(capacity / cap0, 0.05), 0.25)
	reach += (r_target - reach) * 0.03


static func _push_int(arr: Array[int], v: int) -> void:
	arr.append(v)
	if arr.size() > 24:
		arr.remove_at(0)


static func _push_float(arr: Array[float], v: float) -> void:
	arr.append(v)
	if arr.size() > 24:
		arr.remove_at(0)


# ---------------------------------------------------------------- Kapazität und Personal

func adjust_employees(macro: Macro) -> void:
	var target := maxi(1, roundi(capacity * NORMAL_UTILIZATION / (upe * macro.productivity_index)))
	if target < employees:
		var fired := employees - target
		var paid := maxi(0, fired - roundi(employees * NATURAL_ATTRITION))
		if paid > 0:
			var sev := Money.c(paid * wage_month(macro) * SEVERANCE_MONTHS)
			cash -= sev
			_expense("other", sev)
	employees = target


func expand(units: float, macro: Macro, month_index: int) -> int:
	var capex := Money.c(units * cap_cost_unit * macro.cpi)
	cash -= capex
	ppe += capex
	pending.append({"units": units, "ready": month_index + BUILD_MONTHS})
	return capex


func reduce(units: float, macro: Macro) -> void:
	units = minf(units, capacity * 0.5)
	var book := roundi(float(ppe) * units / maxf(capacity + pending_units(), 1.0))
	var proceeds := book / 2
	ppe -= book
	cash += proceeds
	_expense("other", book - proceeds)
	capacity -= units
	adjust_employees(macro)


# ---------------------------------------------------------------- Rückschläge

const SHOCK_KINDS: Array[String] = ["rueckruf", "technik", "kunde", "kosten"]

## Firmenspezifischer Rückschlag. Gibt die Schwere (0–1) für die Kursreaktion zurück.
func apply_shock(kind: String) -> float:
	match kind:
		"rueckruf":
			# Produktrückruf: Imageschaden und einmalige Kosten (~3 % Jahresumsatz)
			brand = maxf(5.0, brand - 12.0)
			var cost := roundi(revenue_ref() * 0.36)
			cash -= cost
			_expense("other", cost)
			return 0.6
		"technik":
			# Technologiesprung verpasst: Produkte veralten
			quality = maxf(5.0, quality - 12.0)
			return 0.5
		"kunde":
			# Großkunde/Vertriebspartner dauerhaft verloren
			reach_base *= 0.9
			reach *= 0.9
			return 0.5
		"kosten":
			# Dauerhafte Ineffizienz (Fehlinvestition, gescheiterte IT-Umstellung)
			material_unit_base *= 1.04
			return 0.4
	return 0.0


static func shock_text(kind: String) -> String:
	match kind:
		"rueckruf":
			return "muss Produkte zurückrufen"
		"technik":
			return "hat einen Technologiesprung verpasst"
		"kunde":
			return "verliert einen Großkunden"
		"kosten":
			return "meldet Probleme mit einer Fehlinvestition"
	return "meldet einen Rückschlag"


# ---------------------------------------------------------------- Quartal und Jahr

func close_quarter(country: Country, year: int, quarter: int) -> Dictionary:
	# Steuerschuld des Vorquartals begleichen
	cash -= tax_payable
	tax_payable = 0
	var ebt := pnl_ebt(q)
	var tax := 0
	if ebt <= 0:
		loss_carryforward += -ebt
	else:
		# Mindestbesteuerung: Verlustvortrag bis 1 Mio. voll, darüber zu 60 %
		var full := Money.c(country.lcf_full_eur)
		var cap := mini(ebt, full) + roundi(maxi(0, ebt - full) * country.lcf_share)
		var used := mini(loss_carryforward, cap)
		loss_carryforward -= used
		tax = roundi((ebt - used) * country.corporate_tax_total())
	_expense("tax", tax)
	tax_payable = tax
	manage_liquidity()

	var ni := pnl_net(q)
	var report := {
		"year": year, "quarter": quarter,
		"revenue": int(q["revenue"]), "ebitda": pnl_ebitda(q), "ebit": pnl_ebit(q),
		"ebt": ebt, "tax": tax, "net_income": ni,
		"eps": Money.eur(ni) / shares_outstanding,
		"cash": cash, "debt": debt, "equity": equity(), "ppe": ppe,
		"inventory": inventory_value, "employees": employees,
		"capacity": capacity, "utilization": avg_util(3), "market_share": market_share,
		"price": price, "quality": quality, "brand": brand,
		"shares": shares_outstanding, "published": false,
	}
	quarter_reports.append(report)
	q = _empty_pnl()
	return report


## Jahresabschluss mit Dividendenvorschlag
func close_year(year: int) -> Dictionary:
	var ni := pnl_net(y)
	var dps := 0.0
	var total := 0
	if ni > 0:
		var payout: float = strat["payout"]
		total = mini(roundi(ni * payout), maxi(0, cash + credit_headroom() - min_cash()))
	# Überschussliquidität zurückgeben, wenn kaum verschuldet:
	# je zur Hälfte Sonderdividende und Aktienrückkauf
	var excess := cash - total - 3 * min_cash()
	var buyback := 0
	if excess > 0 and leverage() < 1.5:
		buyback = excess / 2
		total += excess - buyback
	if total > 0:
		dps = floorf(Money.eur(total) / shares_outstanding * 100.0) / 100.0
	var rev := int(y["revenue"])
	var report := {
		"year": year, "revenue": rev, "ebitda": pnl_ebitda(y), "ebit": pnl_ebit(y),
		"net_income": ni, "eps": Money.eur(ni) / shares_outstanding, "dps": dps, "buyback": buyback,
		"equity": equity(), "debt": debt, "cash": cash, "employees": employees,
		"ebit_margin": float(pnl_ebit(y)) / float(maxi(rev, 1)),
		"market_share": market_share,
	}
	annual_reports.append(report)
	y = _empty_pnl()
	return report


## Zahlt die Dividende aus (Ex-Tag). Gibt die tatsächliche Dividende je Aktie zurück.
func pay_dividend(dps: float) -> float:
	var total := Money.c(dps * shares_outstanding)
	var max_total := maxi(0, cash + credit_headroom() - min_cash() / 2)
	if total > max_total:
		dps = floorf(Money.eur(max_total) / shares_outstanding * 100.0) / 100.0
		total = Money.c(dps * shares_outstanding)
	if total <= 0:
		return 0.0
	cash -= total
	retained -= total
	manage_liquidity()
	return dps


## Aktienrückkauf zum Marktpreis. Eigene Aktien werden eingezogen. Gibt die Stückzahl zurück.
func buy_back(amount: int, price: float) -> int:
	amount = mini(amount, maxi(0, cash - 2 * min_cash()))
	if amount <= 0 or price <= 0.0:
		return 0
	var n := mini(int(Money.eur(amount) / price), shares_outstanding / 10)
	if n <= 0:
		return 0
	var cost := Money.c(n * price)
	cash -= cost
	retained -= cost
	shares_outstanding -= n
	return n


## Kapitalerhöhung gegen Bareinlage: neue Aktien zum Ausgabepreis
func capital_increase(new_shares: int, issue_price: float) -> int:
	var amount := Money.c(new_shares * issue_price)
	cash += amount
	share_capital += amount
	shares_outstanding += new_shares
	manage_liquidity()
	return amount
