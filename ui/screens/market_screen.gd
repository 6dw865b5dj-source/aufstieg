class_name MarketScreen
extends BaseScreen
## Kurslisten aller Anlageklassen, sortier- und filterbar.

const KINDS := [["aktie", "Aktien"], ["etf", "ETFs"], ["anleihe", "Anleihen"], ["rohstoff", "Rohstoffe"],
		["krypto", "Krypto"], ["optionsschein", "Optionsscheine"]]
const COLS := {
	"aktie": [["Ticker", 70], ["Name", 0], ["Branche", 120], ["Kurs", 90], ["Tag", 80], ["1 Jahr", 85], ["KGV", 65], ["Div.-Rendite", 100], ["Marktkap.", 110], ["Analysten", 90], ["Im Depot", 80]],
	"etf": [["Ticker", 80], ["Name", 0], ["Kurs", 90], ["Tag", 80], ["1 Jahr", 85], ["TER", 70], ["Ausschüttung 12 M.", 140], ["Im Depot", 80]],
	"anleihe": [["Ticker", 90], ["Name", 0], ["Kupon", 80], ["Fällig", 100], ["Kurs (clean)", 100], ["Rendite", 80], ["Aufschlag", 90], ["Im Depot", 80]],
	"rohstoff": [["Ticker", 80], ["Name", 0], ["Kurs", 90], ["Tag", 80], ["1 Jahr", 85], ["Kosten p. a.", 100], ["Steuer", 170], ["Im Depot", 80]],
	"krypto": [["Ticker", 70], ["Name", 0], ["Kurs", 110], ["24 h", 80], ["1 Jahr", 90], ["vom Hoch", 90], ["Marktkap.", 110], ["Im Depot", 80]],
	"optionsschein": [["Ticker", 75], ["Name", 0], ["Typ", 60], ["Basiswert", 90], ["Basispreis", 95], ["Fällig", 100], ["Preis", 90], ["Hebel", 70], ["Im Depot", 80]],
}
const KEYS := {
	"aktie": ["t", "name", "ind", "price", "day", "year", "pe", "dy", "cap", "rating", "held"],
	"etf": ["t", "name", "price", "day", "year", "ter", "dy", "held"],
	"anleihe": ["t", "name", "coupon", "mat", "clean", "ytm", "spread", "held"],
	"rohstoff": ["t", "name", "price", "day", "year", "cost", "tax", "held"],
	"krypto": ["t", "name", "price", "day", "year", "ath", "cap", "held"],
	"optionsschein": ["t", "name", "type", "und", "strike", "mat", "price", "lev", "held"],
}

var _kind := "aktie"
var _kind_btns: Dictionary = {}
var _tree: Tree
var _filter: OptionButton
var _filter_ids: Array[String] = []
var _sort_col := 8
var _sort_desc := true
var _sub: Label
var _table_box: VBoxContainer


func build() -> void:
	_sub = title("Börse", "")
	var kinds := UI.hbox(4)
	add_child(kinds)
	for k in KINDS:
		var b := UI.button(str(k[1]), _set_kind.bind(str(k[0])))
		b.toggle_mode = true
		kinds.add_child(b)
		_kind_btns[k[0]] = b
	var bar := UI.hbox()
	add_child(bar)
	_filter = OptionButton.new()
	_filter.item_selected.connect(func(_i: int) -> void:
		force = true
		refresh())
	bar.add_child(_filter)
	bar.add_child(UI.spacer())
	bar.add_child(UI.muted("Klick auf eine Zeile öffnet die Detailseite · Klick auf eine Spalte sortiert"))
	_table_box = UI.vbox(0)
	add_child(_table_box)
	_set_kind("aktie")


func _set_kind(k: String) -> void:
	_kind = k
	for key in _kind_btns.keys():
		_kind_btns[key].button_pressed = key == k
	_filter.clear()
	_filter_ids.clear()
	match k:
		"aktie":
			_filter.add_item("Alle Branchen")
			_filter_ids.append("")
			for ind in world().industries:
				_filter.add_item(ind.name)
				_filter_ids.append(ind.id)
		"anleihe":
			for e in [["Alle Anleihen", ""], ["Staatsanleihen", "staat"], ["Unternehmensanleihen", "firma"]]:
				_filter.add_item(str(e[0]))
				_filter_ids.append(str(e[1]))
		"optionsschein":
			_filter.add_item("Alle Basiswerte")
			_filter_ids.append("")
			var seen := {}
			for wr in world().markets.warrants:
				if wr.listed and not seen.has(wr.underlying):
					seen[wr.underlying] = true
					_filter.add_item(wr.underlying)
					_filter_ids.append(wr.underlying)
		_:
			_filter.add_item("Alle")
			_filter_ids.append("")
	_filter.visible = _filter.item_count > 1
	if _tree != null:
		_tree.queue_free()
	var cols: Array = COLS[k]
	var titles: Array = []
	var widths: Array = []
	for c in cols:
		titles.append(c[0])
		widths.append(c[1])
	_tree = UI.tree(titles, widths, 3 if k == "aktie" else 2)
	_tree.item_selected.connect(_on_select)
	_tree.column_title_clicked.connect(_on_sort)
	_table_box.add_child(_tree)
	_sort_col = {"aktie": 8, "etf": 0, "anleihe": 3, "rohstoff": 0, "krypto": 6, "optionsschein": 5}[k]
	_sort_desc = k == "aktie" or k == "krypto"
	force = true
	refresh()


func _on_sort(col: int, _btn: int) -> void:
	if col == _sort_col:
		_sort_desc = not _sort_desc
	else:
		_sort_col = col
		_sort_desc = col >= 2
	force = true
	refresh()


func _on_select() -> void:
	var it := _tree.get_selected()
	if it != null:
		ui.open_instrument(str(it.get_metadata(0)))


func _dy(w: GameWorld, s: Stock) -> float:
	var dy := 0.0
	for d in s.dividends:
		if int(d["day"]) > w.calendar.day_index - 366:
			dy += float(d["dps"])
	return dy / s.price * 100.0


func _rows() -> Array[Dictionary]:
	var w := world()
	var p := player()
	var flt := ""
	if _filter.selected >= 0 and _filter.selected < _filter_ids.size():
		flt = _filter_ids[_filter.selected]
	var rows: Array[Dictionary] = []
	var day := w.calendar.day_index
	match _kind:
		"aktie":
			for s in w.exchange.listed_stocks():
				if flt != "" and s.company.industry.id != flt:
					continue
				var eps := s.normalized_earnings() / float(s.company.shares_outstanding)
				rows.append({"t": s.ticker, "name": s.title(), "ind": s.company.industry.name, "price": s.price,
						"day": s.day_change_pct(), "year": s.change_pct(252), "pe": s.price / eps if eps > 0.0 else NAN,
						"dy": _dy(w, s), "cap": s.market_cap(), "rating": s.analyst_rating(), "held": p.shares_held(s.ticker)})
		"etf":
			for i in w.markets.listed("etf"):
				var e: EtfInstrument = i
				var d12 := 0.0
				for d in e.distributions:
					if int(d["day"]) > day - 366:
						d12 += float(d["amount"])
				rows.append({"t": e.ticker, "name": e.title(), "price": e.price, "day": e.day_change_pct(),
						"year": e.change_pct(252), "ter": e.ter * 100.0, "dy": d12 / e.price * 100.0, "held": p.shares_held(e.ticker)})
		"anleihe":
			for i in w.markets.listed("anleihe"):
				var b: BondInstrument = i
				if (flt == "staat" and b.issuer != null) or (flt == "firma" and b.issuer == null):
					continue
				rows.append({"t": b.ticker, "name": b.title(), "coupon": b.coupon, "mat": b.maturity_day,
						"clean": b.clean_price(day), "ytm": NAN if b.defaulted else b.ytm,
						"spread": b.credit_spread if b.issuer != null else 0.0, "held": p.shares_held(b.ticker)})
		"rohstoff":
			for i in w.markets.listed("rohstoff"):
				var c: CommodityEtc = i
				rows.append({"t": c.ticker, "name": c.title(), "price": c.price, "day": c.day_change_pct(),
						"year": c.change_pct(252), "cost": c.roll * 100.0,
						"tax": "nach 1 Jahr steuerfrei" if c.tax_class == Instrument.TaxClass.PRIVAT else "Abgeltungssteuer",
						"held": p.shares_held(c.ticker)})
		"krypto":
			for i in w.markets.listed("krypto"):
				var k: CryptoCoin = i
				rows.append({"t": k.ticker, "name": k.title(), "price": k.price, "day": k.day_change_pct(),
						"year": k.change_pct(365), "ath": (k.price / k.ath - 1.0) * 100.0, "cap": k.market_cap(),
						"held": p.shares_held(k.ticker)})
		"optionsschein":
			for i in w.markets.listed("optionsschein"):
				var o: WarrantInstrument = i
				if flt != "" and o.underlying != flt:
					continue
				rows.append({"t": o.ticker, "name": o.title(), "type": "Call" if o.is_call else "Put", "und": o.underlying,
						"strike": o.strike, "mat": o.expiry_day, "price": o.price, "lev": o.leverage(), "held": p.shares_held(o.ticker)})
	var keys: Array = KEYS[_kind]
	var key: String = keys[mini(_sort_col, keys.size() - 1)]
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var va: Variant = a[key]
		var vb: Variant = b[key]
		if va is float and is_nan(va):
			return false
		if vb is float and is_nan(vb):
			return true
		return va > vb if _sort_desc else va < vb)
	return rows


static func _pr(v: float) -> String:
	return Money.num(v, 4 if v < 1.0 else 2)


static func _opt_pct(v: float, dec: int = 1) -> String:
	return "–" if is_nan(v) else UI.signed_pct(v, dec)


func refresh() -> void:
	if not needs_rebuild():
		return
	var rows := _rows()
	var w := world()
	_sub.text = "%d Werte · %s %s · Leitzins %s" % [rows.size(), StockExchange.INDEX_NAME, Money.num(w.exchange.index_level, 0), Money.pct(w.macro.policy_rate)]
	_tree.clear()
	var root := _tree.create_item()
	var muted := UITheme.MUTED
	for r in rows:
		var held: int = r["held"]
		var hs := Money.num(float(held), 0) if held > 0 else ""
		var cells: Array = []
		var colors: Array = []
		match _kind:
			"aktie":
				var rc := UITheme.TEXT
				if r["rating"] == "Kaufen":
					rc = UITheme.GREEN
				elif r["rating"] == "Verkaufen":
					rc = UITheme.RED
				cells = [r["t"], r["name"], r["ind"], _pr(r["price"]), UI.signed_pct(r["day"]), _opt_pct(r["year"]),
						"–" if is_nan(r["pe"]) else Money.num(r["pe"], 1), Money.pct(r["dy"], 1) if r["dy"] > 0.0 else "–",
						Money.fmt_big(r["cap"]), r["rating"], hs]
				colors = [UITheme.ACCENT, null, muted, null, UITheme.sign_color(r["day"]), muted if is_nan(r["year"]) else UITheme.sign_color(r["year"]),
						null, null, null, rc, UITheme.ACCENT]
			"etf":
				cells = [r["t"], r["name"], _pr(r["price"]), UI.signed_pct(r["day"]), _opt_pct(r["year"]), Money.pct(r["ter"]),
						Money.pct(r["dy"], 1) if r["dy"] > 0.0 else "–", hs]
				colors = [UITheme.ACCENT, null, null, UITheme.sign_color(r["day"]), muted if is_nan(r["year"]) else UITheme.sign_color(r["year"]), muted, null, UITheme.ACCENT]
			"anleihe":
				cells = [r["t"], r["name"], Money.pct(r["coupon"], 3), SimCalendar.date_str(r["mat"]), Money.num(r["clean"], 2),
						"Ausfall" if is_nan(r["ytm"]) else Money.pct(r["ytm"]), "–" if r["spread"] <= 0.0 else Money.pct(r["spread"]), hs]
				colors = [UITheme.ACCENT, null, null, muted, null, UITheme.RED if is_nan(r["ytm"]) else null, muted, UITheme.ACCENT]
			"rohstoff":
				cells = [r["t"], r["name"], _pr(r["price"]), UI.signed_pct(r["day"]), _opt_pct(r["year"]), Money.pct(r["cost"]), r["tax"], hs]
				colors = [UITheme.ACCENT, null, null, UITheme.sign_color(r["day"]), muted if is_nan(r["year"]) else UITheme.sign_color(r["year"]), muted, muted, UITheme.ACCENT]
			"krypto":
				cells = [r["t"], r["name"], _pr(r["price"]), UI.signed_pct(r["day"]), _opt_pct(r["year"], 0), UI.signed_pct(r["ath"], 0), Money.fmt_big(r["cap"]), hs]
				colors = [UITheme.ACCENT, null, null, UITheme.sign_color(r["day"]), muted if is_nan(r["year"]) else UITheme.sign_color(r["year"]), UITheme.sign_color(r["ath"]), null, UITheme.ACCENT]
			"optionsschein":
				cells = [r["t"], r["name"], r["type"], r["und"], Money.num(r["strike"], 2), SimCalendar.date_str(r["mat"]), Money.num(r["price"], 3), Money.num(r["lev"], 1), hs]
				colors = [UITheme.ACCENT, null, UITheme.GREEN if r["type"] == "Call" else UITheme.RED, muted, null, muted, null, null, UITheme.ACCENT]
		var it := UI.tree_row(_tree, root, cells, colors)
		it.set_metadata(0, r["t"])
	_tree.custom_minimum_size.y = 40 + maxi(1, rows.size()) * 33
