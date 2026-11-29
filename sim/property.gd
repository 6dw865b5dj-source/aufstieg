class_name Property
extends RefCounted
## Ein Immobilienobjekt: Angebot am Markt oder im Besitz des Spielers.
## Geldbeträge in Cent, Mieten in Euro je m² und Monat (kalt).

const ENERGY := ["A", "B", "C", "D", "E", "F", "G", "H"]
const ENERGY_VALUE: Array[float] = [1.06, 1.04, 1.02, 1.0, 0.97, 0.94, 0.9, 0.86]

var id := 0
var city := ""
var type := "wohnung"
var size := 60.0  ## Wohn- bzw. Nutzfläche m²
var units := 1
var year_built := 1990
var condition := 0.65  ## 0 = abbruchreif, 1 = neuwertig
var energy := 3  ## Index in ENERGY
var occupied := 0  ## vermietete Einheiten (inkl. säumiger Mieter)
var rent_m2 := 0.0  ## durchschnittliche Vertragsmiete der vermieteten Einheiten
var arrears: Array[int] = []  ## säumige Einheiten: verbleibende Monate ohne Zahlung
var rent_level := 1.0  ## Angebotsmiete bei Neuvermietung relativ zur Marktmiete
var auto_rent := true  ## Hausverwaltung erhöht die Miete automatisch, sobald zulässig

# Angebot
var ask := 0
var reserve := 0
var makler_pct := 0.0
var listed_until := 0
var offers := 0

# Besitz
var purchase_day := -1
var purchase_price := 0
var acq_cost := 0  ## Anschaffungskosten inkl. Nebenkosten (und nachträglicher Herstellungskosten)
var building_basis := 0  ## AfA-Bemessungsgrundlage
var afa_rate := 0.02
var afa_total := 0
var renov_window := 0  ## Sanierungskosten in den ersten 3 Jahren (15-%-Grenze)
var self_use := false
var self_use_since := -1
var for_sale := 0  ## Angebotspreis beim Verkauf (Cent), 0 = nicht inseriert
var renovating_until := -1
var last_rent_change := -1
var rent_hist: Array = []  ## [[Tag, Miete je m²], …] für die Kappungsgrenze
var loan: Dictionary = {}


func type_name(defs: Dictionary) -> String:
	return str(defs[type]["name"])


func age(year: int) -> int:
	return maxi(0, year - year_built)


func energy_name() -> String:
	return ENERGY[energy]


func unit_size() -> float:
	return size / units


func paying_units() -> int:
	return occupied - arrears.size()


func vacant_units() -> int:
	return units - occupied


## Monatliche Kaltmiete aller zahlenden Mieter (Cent)
func rent_month() -> int:
	return Money.c(rent_m2 * unit_size() * paying_units())


func contract_rent_month() -> int:
	return Money.c(rent_m2 * unit_size() * occupied)


func title(defs: Dictionary, cities: Dictionary) -> String:
	var c: Dictionary = cities[city]
	if type == "wohnung":
		return "%s, %s m² (Bj. %d)" % [c["name"], Money.num(size, 0), year_built]
	return "%s in %s, %s m² (%d Einh.)" % [type_name(defs), c["name"], Money.num(size, 0), units]


## Miete bezogen auf die Fläche in der Vergangenheit (Kappungsgrenze)
func rent_at(day: int) -> float:
	var r := rent_m2
	for i in range(rent_hist.size() - 1, -1, -1):
		var e: Array = rent_hist[i]
		if int(e[0]) <= day:
			return float(e[1])
		r = float(e[1])
	return r


func note_rent(day: int) -> void:
	rent_hist.append([day, rent_m2])
	if rent_hist.size() > 40:
		rent_hist.remove_at(0)
