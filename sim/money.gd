class_name Money
extends RefCounted
## Geld wird in Cent als int (64 Bit) gespeichert, damit keine Rundungsfehler
## in der Buchhaltung entstehen. Hilfsfunktionen für Umrechnung und Anzeige.


static func c(eur: float) -> int:
	return roundi(eur * 100.0)


static func eur(cents: int) -> float:
	return cents / 100.0


## "1.234.567,89 €"
static func fmt(cents: int) -> String:
	var neg := cents < 0
	var a: int = absi(cents)
	var euros: int = a / 100
	var ct: int = a % 100
	return ("-" if neg else "") + _group(euros) + "," + ("%02d" % ct) + " €"


## Kurzform für große Beträge: "1,23 Mrd €", "456,7 Mio €"
static func fmt_big(eur_value: float) -> String:
	var a := absf(eur_value)
	var s := ""
	if a >= 1e9:
		s = "%.2f Mrd €" % (eur_value / 1e9)
	elif a >= 1e6:
		s = "%.1f Mio €" % (eur_value / 1e6)
	elif a >= 1e4:
		s = "%.1f Tsd €" % (eur_value / 1e3)
	else:
		s = "%.2f €" % eur_value
	return s.replace(".", ",")


## Zahl im deutschen Format mit Tausenderpunkten: num(1234.5, 2) -> "1.234,50"
static func num(v: float, decimals: int = 2) -> String:
	var neg := v < 0.0
	var a := absf(v)
	var scale := pow(10.0, decimals)
	var total := int(roundf(a * scale))
	var whole := total / int(scale)
	var frac := total % int(scale)
	var s := _group(whole)
	if decimals > 0:
		s += "," + str(frac).pad_zeros(decimals)
	return ("-" if neg and total != 0 else "") + s


## Prozent mit Vorzeichen: signed_pct(3.2) -> "+3,20 %"
static func signed_pct(v: float, decimals: int = 2) -> String:
	return ("+" if v > 0.0 else "") + pct(v, decimals)


## Prozent im deutschen Format: pct(9.9) -> "9,90 %"
static func pct(v: float, decimals: int = 2) -> String:
	return num(v, decimals) + " %"


static func _group(n: int) -> String:
	var s := str(n)
	var out := ""
	var cnt := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		cnt += 1
		if cnt % 3 == 0 and i > 0:
			out = "." + out
	return out
