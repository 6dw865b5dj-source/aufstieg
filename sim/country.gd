class_name Country
extends RefCounted
## Ein Land: Währung, Zentralbank-Parameter, Steuerrecht, Feiertage.
## Vorbereitet für mehrere Länder (Ausbaustufe).

var name := ""
var currency := "EUR"
var start_year := 2027

# Zentralbank
var cb_name := ""
var r_star := 0.5
var inflation_target := 2.0
var meeting_interval_days := 42
var rate_step := 0.25
var rate_floor := 0.0
var start_rate := 2.5

# Makro
var trend_growth := 1.3
var nairu := 5.5
var productivity_growth := 1.0
var start_inflation := 2.0
var start_unemployment := 5.5

# Steuern (Prozent)
var corporate_rate := 15.0
var soli_rate := 5.5
var trade_tax_rate := 14.0
var lcf_full_eur := 1000000.0
var lcf_share := 0.6
var capital_gains_rate := 25.0
var saver_allowance_eur := 1000.0

var holidays_fixed: Array = []
var holidays_easter_offsets: Array = []

var income_tax: Dictionary = {}
var social_security: Dictionary = {}
var banking: Dictionary = {}


func from_dict(d: Dictionary) -> void:
	name = d["name"]
	currency = d["currency"]
	start_year = int(d["start_year"])
	var cb: Dictionary = d["central_bank"]
	cb_name = cb["name"]
	r_star = cb["r_star"]
	inflation_target = cb["inflation_target"]
	meeting_interval_days = int(cb["meeting_interval_days"])
	rate_step = cb["step"]
	rate_floor = cb["floor"]
	start_rate = cb["start_rate"]
	var mc: Dictionary = d["macro"]
	trend_growth = mc["trend_growth"]
	nairu = mc["nairu"]
	productivity_growth = mc["productivity_growth"]
	start_inflation = mc["start_inflation"]
	start_unemployment = mc["start_unemployment"]
	var tx: Dictionary = d["taxes"]
	corporate_rate = tx["corporate_rate"]
	soli_rate = tx["soli_rate"]
	trade_tax_rate = tx["trade_tax_rate"]
	lcf_full_eur = tx["loss_carryforward_full_eur"]
	lcf_share = tx["loss_carryforward_share"]
	capital_gains_rate = tx["capital_gains_rate"]
	saver_allowance_eur = tx["saver_allowance_eur"]
	holidays_fixed = d["holidays_fixed"]
	holidays_easter_offsets = d["holidays_easter_offsets"]
	income_tax = d["income_tax"]
	social_security = d["social_security"]
	banking = d["banking"]


## Abgeltungssteuer inkl. Solidaritätszuschlag (ohne Kirchensteuer) als Anteil
func capital_tax_rate() -> float:
	return capital_gains_rate / 100.0 * (1.0 + soli_rate / 100.0)


## Einkommensteuer nach Grundtarif für ein zu versteuerndes Jahreseinkommen (Euro)
func income_tax_year(zve: float) -> float:
	var t := income_tax
	zve = floorf(maxf(zve, 0.0))
	var tax := 0.0
	if zve <= float(t["basic_allowance"]):
		tax = 0.0
	elif zve <= float(t["zone2_end"]):
		var yy := (zve - float(t["basic_allowance"])) / 10000.0
		tax = (float(t["a2"]) * yy + float(t["b2"])) * yy
	elif zve <= float(t["zone3_end"]):
		var z := (zve - float(t["zone2_end"])) / 10000.0
		tax = (float(t["a3"]) * z + float(t["b3"])) * z + float(t["c3"])
	elif zve <= float(t["zone4_end"]):
		tax = float(t["r4"]) * zve - float(t["d4"])
	else:
		tax = float(t["r5"]) * zve - float(t["d5"])
	return floorf(tax)


## Solidaritätszuschlag auf die Einkommensteuer (Freigrenze mit Milderungszone vereinfacht)
func soli_on_income_tax(tax: float) -> float:
	var free := float(income_tax["soli_exemption_tax"])
	if tax <= free:
		return 0.0
	return minf(tax * soli_rate / 100.0, (tax - free) * 0.119)


## Zu versteuerndes Jahreseinkommen eines Arbeitnehmers aus dem Monatsbrutto (vereinfacht)
func zve_from_gross(gross_month: float) -> float:
	var ss := social_security
	var sv := minf(gross_month, float(ss["ceiling_month"])) * float(ss["employee_rate"])
	return maxf(0.0, gross_month * 12.0 - float(income_tax["werbungskosten"])
			- float(income_tax["sonderausgaben"]) - sv * 12.0 * float(ss["vorsorge_share"]))


## Nettogehalt pro Monat (Steuerklasse I, ohne Kirchensteuer) aus dem Monatsbrutto
func net_salary(gross_month: float) -> Dictionary:
	var ss := social_security
	var base := minf(gross_month, float(ss["ceiling_month"]))
	var sv := base * float(ss["employee_rate"])
	var zve := zve_from_gross(gross_month)
	var lst := income_tax_year(zve)
	var soli := soli_on_income_tax(lst)
	var tax_m := (lst + soli) / 12.0
	return {"gross": gross_month, "social": sv, "tax": tax_m, "net": gross_month - sv - tax_m}


## Gesamtsteuerlast einer Kapitalgesellschaft (KSt + Soli + GewSt) als Anteil
func corporate_tax_total() -> float:
	return corporate_rate / 100.0 * (1.0 + soli_rate / 100.0) + trade_tax_rate / 100.0
