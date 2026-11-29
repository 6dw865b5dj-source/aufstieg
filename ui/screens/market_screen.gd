class_name MarketScreen
extends BaseScreen
## Kursliste aller börsennotierten Unternehmen, sortier- und filterbar.

const COLS := ["Ticker", "Name", "Branche", "Kurs", "Tag", "1 Jahr", "KGV", "Div.-Rendite", "Marktkap.", "Im Depot"]

var _tree: Tree
var _filter: OptionButton
var _sort_col := 8
var _sort_desc := true
var _sub: Label
var _ind_ids: Array[String] = []


func build() -> void:
	_sub = title("Börse", "")
	var bar := UI.hbox()
	add_child(bar)
	bar.add_child(UI.muted("Branche:"))
	_filter = UI.option(["Alle Branchen"])
	for ind in world().industries:
		_filter.add_item(ind.name)
		_ind_ids.append(ind.id)
	_filter.item_selected.connect(func(_i: int) -> void:
		force = true
		refresh())
	bar.add_child(_filter)
	bar.add_child(UI.spacer())
	bar.add_child(UI.muted("Klick auf eine Zeile öffnet das Firmenprofil · Klick auf eine Spalte sortiert"))
	_tree = UI.tree(COLS, [70, 0, 120, 90, 80, 85, 65, 100, 110, 80], 3)
	_tree.custom_minimum_size.y = 560
	_tree.item_selected.connect(_on_select)
	_tree.column_title_clicked.connect(_on_sort)
	add_child(_tree)


func _on_sort(col: int, _btn: int) -> void:
	if col == _sort_col:
		_sort_desc = not _sort_desc
	else:
		_sort_col = col
		_sort_desc = col >= 3
	force = true
	refresh()


func _on_select() -> void:
	var it := _tree.get_selected()
	if it != null:
		ui.open_company(str(it.get_metadata(0)))


func refresh() -> void:
	if not needs_rebuild():
		return
	var w := world()
	var p := player()
	var fi := _filter.selected
	var rows: Array[Dictionary] = []
	for s in w.exchange.listed_stocks():
		var c := s.company
		if fi > 0 and c.industry.id != _ind_ids[fi - 1]:
			continue
		var n := s.closes.size()
		var day_chg := 0.0
		if n >= 2:
			day_chg = (s.closes[n - 1] / s.closes[n - 2] - 1.0) * 100.0
		var y_chg := NAN
		if n > 252:
			y_chg = (s.closes[n - 1] / s.closes[n - 253] - 1.0) * 100.0
		var eps := s.e_smooth / float(c.shares_outstanding)
		var pe := s.price / eps if eps > 0.0 else NAN
		var dy := 0.0
		for d in s.dividends:
			if int(d["day"]) > w.calendar.day_index - 366:
				dy += float(d["dps"])
		dy = dy / s.price * 100.0
		rows.append({"t": s.ticker, "name": c.name, "ind": c.industry.name, "price": s.price,
				"day": day_chg, "year": y_chg, "pe": pe, "dy": dy, "cap": s.market_cap(),
				"held": p.shares_held(s.ticker)})
	var keys := ["t", "name", "ind", "price", "day", "year", "pe", "dy", "cap", "held"]
	var key: String = keys[_sort_col]
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var va: Variant = a[key]
		var vb: Variant = b[key]
		if va is float and is_nan(va):
			return false
		if vb is float and is_nan(vb):
			return true
		return va > vb if _sort_desc else va < vb)
	_sub.text = "%d Werte · %s %s" % [rows.size(), StockExchange.INDEX_NAME, Money.num(w.exchange.index_level, 0)]
	_tree.clear()
	var root := _tree.create_item()
	for r in rows:
		var held: int = r["held"]
		var it := UI.tree_row(_tree, root, [
			r["t"], r["name"], r["ind"], Money.num(r["price"]), UI.signed_pct(r["day"]),
			"–" if is_nan(r["year"]) else UI.signed_pct(r["year"], 1),
			"–" if is_nan(r["pe"]) else Money.num(r["pe"], 1), Money.pct(r["dy"], 1) if r["dy"] > 0.0 else "–",
			Money.fmt_big(r["cap"]), str(held) if held > 0 else "",
		], [UITheme.ACCENT, null, UITheme.MUTED, null, UITheme.sign_color(r["day"]),
			UITheme.MUTED if is_nan(r["year"]) else UITheme.sign_color(r["year"]), null, null, null, UITheme.ACCENT])
		it.set_metadata(0, r["t"])
	_tree.custom_minimum_size.y = 40 + rows.size() * 31
