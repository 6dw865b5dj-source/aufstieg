class_name SimCalendar
extends RefCounted
## Spielkalender: 1 Tick = 1 Kalendertag. Handelstage sind Mo–Fr ohne Feiertage
## (feste Feiertage plus bewegliche um Ostern).

const MONTH_NAMES: Array[String] = ["Januar", "Februar", "März", "April", "Mai", "Juni",
		"Juli", "August", "September", "Oktober", "November", "Dezember"]

var day_index := 0  ## Tage seit 1970-01-01
var year := 1970
var month := 1
var day := 1
var weekday := 4  ## 0 = Sonntag

var fixed_holidays: Array = []  ## "MM-DD"
var easter_offsets: Array = []  ## Tage relativ zum Ostersonntag
var _holiday_year := -1
var _holidays: Dictionary = {}


func setup(start_year: int, p_fixed: Array, p_easter: Array) -> void:
	fixed_holidays = p_fixed
	easter_offsets = p_easter
	day_index = days_from_date(start_year, 1, 1)
	_refresh()


func advance() -> void:
	day_index += 1
	_refresh()


func is_weekend() -> bool:
	return weekday == 0 or weekday == 6


func is_holiday() -> bool:
	if _holiday_year != year:
		_build_holidays(year)
	return _holidays.has(day_index)


func is_trading_day() -> bool:
	return not is_weekend() and not is_holiday()


func quarter() -> int:
	return (month - 1) / 3 + 1


func date_string() -> String:
	return "%04d-%02d-%02d" % [year, month, day]


func date_de() -> String:
	return "%02d.%02d.%04d" % [day, month, year]


## Datum eines Tagesindex: "dd.mm.yyyy" oder kurz "dd.mm.yy"
static func date_str(day_index: int, short: bool = false) -> String:
	var d: Dictionary = Time.get_date_dict_from_unix_time(day_index * 86400)
	if short:
		return "%02d.%02d.%02d" % [d["day"], d["month"], int(d["year"]) % 100]
	return "%02d.%02d.%04d" % [d["day"], d["month"], d["year"]]


static func days_from_date(y: int, mo: int, d: int) -> int:
	var unix := Time.get_unix_time_from_datetime_dict({
		"year": y, "month": mo, "day": d, "hour": 0, "minute": 0, "second": 0})
	return int(unix / 86400)


static func easter_sunday(y: int) -> Vector2i:
	# Anonymer gregorianischer Algorithmus; Rückgabe (Monat, Tag)
	var a := y % 19
	var b := y / 100
	var c := y % 100
	var d := b / 4
	var e := b % 4
	var f := (b + 8) / 25
	var g := (b - f + 1) / 3
	var h := (19 * a + b - d - g + 15) % 30
	var i := c / 4
	var k := c % 4
	var l := (32 + 2 * e + 2 * i - h - k) % 7
	var m := (a + 11 * h + 22 * l) / 451
	var mo := (h + l - 7 * m + 114) / 31
	var dd := ((h + l - 7 * m + 114) % 31) + 1
	return Vector2i(mo, dd)


func _refresh() -> void:
	var dd: Dictionary = Time.get_date_dict_from_unix_time(day_index * 86400)
	year = dd["year"]
	month = dd["month"]
	day = dd["day"]
	weekday = dd["weekday"]


func _build_holidays(y: int) -> void:
	_holidays.clear()
	_holiday_year = y
	for s in fixed_holidays:
		var parts: PackedStringArray = str(s).split("-")
		_holidays[days_from_date(y, int(parts[0]), int(parts[1]))] = true
	var e := easter_sunday(y)
	var easter_day := days_from_date(y, e.x, e.y)
	for off in easter_offsets:
		_holidays[easter_day + int(off)] = true
