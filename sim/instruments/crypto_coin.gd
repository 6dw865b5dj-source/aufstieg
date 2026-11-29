class_name CryptoCoin
extends Instrument
## Fiktive Kryptowährung ohne Fundamentalwert. Kurs folgt Stimmungsphasen
## (normal, Hype, Crash), reagiert verstärkt auf den Aktienmarkt und wird rund um
## die Uhr gehandelt. Coins können neu entstehen und wertlos eingestellt werden.

enum Phase { NORMAL, HYPE, CRASH }
const PHASE_NAMES: Array[String] = ["ruhig", "Hype", "Crash"]

var vol := 0.9
var beta := 1.5
var trend := 0.0  ## langfristiger Verbreitungstrend je Tag (log)
var phase: int = Phase.NORMAL
var ath := 0.0
var low_days := 0
var launch_day := 0
var spread := 0.004
var volume := 5e6
var supply := 1e7  ## umlaufende Coins (für die Marktkapitalisierung)


func _init() -> void:
	kind = "krypto"
	tax_class = TaxClass.PRIVAT
	trades_daily = true
	collateral_rate = 0.0
	unit_label = "Coin"


func half_spread() -> float:
	return spread


func daily_vol() -> float:
	return vol / sqrt(365.0)


func adv() -> float:
	return volume


func market_cap() -> float:
	return price * supply


## Ein Kalendertag. m = Marktfaktor der Börse (0 an Tagen ohne Börsenhandel).
## Gibt true zurück, wenn das Projekt eingestellt wird.
func step(rng: SimRng, m: float) -> bool:
	match phase:
		Phase.NORMAL:
			if rng.chance(0.004):
				phase = Phase.HYPE
		Phase.HYPE:
			if rng.chance(0.012):
				phase = Phase.CRASH
		Phase.CRASH:
			if rng.chance(0.02):
				phase = Phase.NORMAL
	var drift := trend
	if phase == Phase.HYPE:
		drift += 0.008
	elif phase == Phase.CRASH:
		drift -= 0.012
	var dl := drift + beta * m + rng.normal(0.0, vol / sqrt(365.0))
	price = maxf(price * exp(dl), 0.0001)
	ath = maxf(ath, price)
	if price < ath * 0.05:
		low_days += 1
	else:
		low_days = 0
	return low_days > 60 and rng.chance(0.02)


## Beobachtbare Stimmung aus der Kursentwicklung (die Marktphase selbst ist verdeckt)
func mood_text() -> String:
	var c := change_pct(30)
	if is_nan(c):
		return "–"
	if c > 40.0:
		return "Euphorie (%s)" % Money.signed_pct(c, 0)
	if c > 10.0:
		return "optimistisch (%s)" % Money.signed_pct(c, 0)
	if c > -10.0:
		return "abwartend (%s)" % Money.signed_pct(c, 0)
	if c > -35.0:
		return "nervös (%s)" % Money.signed_pct(c, 0)
	return "Panik (%s)" % Money.signed_pct(c, 0)


func info(w: GameWorld) -> Array:
	return [
		["Marktkapitalisierung", Money.fmt_big(market_cap())],
		["Allzeithoch", Money.num(ath, 4 if ath < 1.0 else 2) + " €"],
		["Abstand zum Hoch", Money.signed_pct((price / ath - 1.0) * 100.0, 1)],
		["Stimmung (30 Tage)", mood_text()],
		["Volatilität (60 T.)", Money.pct(recent_vol(60, 365.0) * 100.0, 0)],
		["Handel", "rund um die Uhr über Kryptobörse (0,5 % Gebühr)"],
		["Steuer", "privates Veräußerungsgeschäft – nach 1 Jahr steuerfrei, sonst persönlicher Steuersatz (Freigrenze 1.000 €)"],
		["Im Netz seit", SimCalendar.date_str(launch_day)],
	]
