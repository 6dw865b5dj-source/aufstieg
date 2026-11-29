class_name CompanyScreen
extends BaseScreen
## Firmenprofil: Kurschart, Kennzahlen, Quartalsberichte und Ordermaske.

const RANGES := [["1M", 21], ["6M", 126], ["1J", 252], ["5J", 1260], ["Max", 0]]

var ticker := ""
var _range := 252
var _title: Label
var _sub: Label
var _price: Label
var _chg: Label
var _chart: LineChart
var _range_btns: Array[Button] = []
var _kv: Dictionary
var _reports: Tree
var _holding: Label

# Ordermaske
var _side: OptionButton
var _shares: SpinBox
var _kind: OptionButton
var _limit: SpinBox
var _validity: OptionButton
var _preview: Label
var _result: Label


func set_ticker(t: String) -> void:
	if t != ticker:
		ticker = t
		var s := _stock()
		if s != null and _limit != null:
			_limit.value = snappedf(s.price, 0.01)
			_shares.value = 1


func _stock() -> Stock:
	return world().exchange.by_ticker.get(ticker)


func build() -> void:
	var head := UI.hbox(14)
	add_child(head)
	head.add_child(UI.button("← Börse", ui.show_screen.bind("market")))
	_title = UI.label("", 26)
	head.add_child(_title)
	_sub = UI.muted("", 15)
	_sub.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(_sub)
	head.add_child(UI.spacer())
	_price = UI.label("", 26)
	head.add_child(_price)
	_chg = UI.label("", 17)
	_chg.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(_chg)

	var top := UI.hbox(12)
	add_child(top)
	var cc := UI.card("Kursverlauf")
	cc.size_flags_stretch_ratio = 2.0
	top.add_child(cc)
	var rb := UI.hbox(4)
	UI.body(cc).add_child(rb)
	for r in RANGES:
		var b := UI.button(str(r[0]), _set_range.bind(int(r[1])))
		b.toggle_mode = true
		rb.add_child(b)
		_range_btns.append(b)
	_chart = LineChart.new()
	_chart.custom_minimum_size.y = 300
	UI.body(cc).add_child(_chart)

	var oc := UI.card("Order")
	oc.custom_minimum_size.x = 360
	oc.size_flags_horizontal = Control.SIZE_FILL
	top.add_child(oc)
	var ob := UI.body(oc)
	_holding = UI.muted("")
	_holding.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ob.add_child(_holding)
	var g := GridContainer.new()
	g.columns = 2
	ob.add_child(g)
	g.add_child(UI.muted("Richtung"))
	_side = UI.option(["Kaufen", "Verkaufen"])
	g.add_child(_side)
	g.add_child(UI.muted("Stück"))
	var sh := UI.hbox(4)
	_shares = UI.spin(1, 10000000, 1, 1)
	sh.add_child(_shares)
	sh.add_child(UI.button("Max", _set_max))
	g.add_child(sh)
	g.add_child(UI.muted("Ordertyp"))
	_kind = UI.option(["Bestens / Billigst", "Limit", "Stopp"])
	g.add_child(_kind)
	g.add_child(UI.muted("Limit / Stopp"))
	_limit = UI.spin(0.01, 1000000, 0.01, 1, " €")
	g.add_child(_limit)
	g.add_child(UI.muted("Gültigkeit"))
	_validity = UI.option(["Nächster Handelstag", "Bis auf Widerruf (1 Jahr)"])
	g.add_child(_validity)
	_preview = UI.label("", 14)
	_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ob.add_child(_preview)
	ob.add_child(UI.button("Order aufgeben", _submit))
	_result = UI.label("", 14)
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ob.add_child(_result)
	for c in [_side, _kind, _validity]:
		c.item_selected.connect(func(_i: int) -> void: _update_preview())
	_shares.value_changed.connect(func(_v: float) -> void: _update_preview())
	_limit.value_changed.connect(func(_v: float) -> void: _update_preview())

	var mid := UI.hbox(12)
	add_child(mid)
	var kc := UI.card("Kennzahlen")
	mid.add_child(kc)
	_kv = UI.kv(UI.body(kc), ["Marktkapitalisierung", "KGV (normalisiert)", "KBV", "Dividendenrendite",
			"Umsatz (12 M.)", "Gewinn (12 M.)", "EBIT-Marge", "Eigenkapitalquote", "Nettoverschuldung",
			"Mitarbeiter", "Marktanteil", "Beta"], 2)
	var rc := UI.card("Quartalsberichte")
	add_child(rc)
	_reports = UI.tree(["Quartal", "Umsatz", "EBIT", "Gewinn", "Gewinn/Aktie", "Marge"], [90, 0, 120, 120, 110, 80], 1)
	_reports.custom_minimum_size.y = 290
	UI.body(rc).add_child(_reports)
	_set_range(252)


func _set_range(n: int) -> void:
	_range = n
	for i in RANGES.size():
		_range_btns[i].button_pressed = int(RANGES[i][1]) == n
	_update_chart()


func _update_chart() -> void:
	var s := _stock()
	if s == null:
		return
	var v := tail32(s.closes, _range)
	var dh := world().exchange.day_hist
	var days := PackedInt32Array()
	if s.listed and dh.size() >= v.size():
		days = dh.slice(dh.size() - v.size())
	_chart.set_data(v, days)


func _set_max() -> void:
	var s := _stock()
	if s == null:
		return
	var p := player()
	if _side.selected == 1:
		_shares.value = maxi(1, p.shares_held(ticker))
	else:
		var px := s.price * 1.01
		var n := int(Money.eur(p.giro) / px)
		while n > 0 and Money.c(px * n) + p.order_fee(px * n) > p.giro:
			n -= 1
		_shares.value = maxi(1, n)
	_update_preview()


func _order_kind() -> String:
	return ["market", "limit", "stop"][_kind.selected]


func _update_preview() -> void:
	var s := _stock()
	if s == null or not s.listed:
		_preview.text = "Dieses Wertpapier wird nicht mehr gehandelt."
		return
	var p := player()
	var side := "buy" if _side.selected == 0 else "sell"
	var n := int(_shares.value)
	_limit.editable = _kind.selected != 0
	var pv := p.preview_order(world(), ticker, side, n)
	if pv.is_empty():
		_preview.text = ""
		return
	var lines: Array[String] = []
	var q := world().exchange.quote(ticker)
	lines.append("Geld %s · Brief %s (Spanne %s)" % [Money.num(q["bid"]), Money.num(q["ask"]), Money.pct(q["spread_pct"])])
	lines.append("Erwarteter Kurs: %s €   Volumen: %s" % [Money.num(pv["price"]), Money.fmt(pv["value"])])
	lines.append("Gebühr (%s): %s" % [p.broker()["name"], Money.fmt(pv["fee"])])
	if side == "buy":
		lines.append("Gesamt: %s   (Girokonto: %s)" % [Money.fmt(pv["total"]), Money.fmt(p.giro)])
	else:
		lines.append("Ergebnis vor Steuern: %s" % UI.signed_money(pv["gain"]))
		lines.append("Geschätzte Steuer: %s   Erlös: %s" % [Money.fmt(pv["tax_est"]), Money.fmt(int(pv["total"]) - int(pv["tax_est"]))])
	if float(pv["impact_pct"]) > 0.2:
		lines.append("Hinweis: Die Order bewegt den Kurs um ca. %s." % Money.pct(pv["impact_pct"]))
	if not world().calendar.is_trading_day():
		lines.append("Heute ist kein Handelstag – die Order wird am nächsten Handelstag geprüft.")
	_preview.text = "\n".join(lines)


func _submit() -> void:
	var p := {"ticker": ticker, "side": "buy" if _side.selected == 0 else "sell",
			"shares": int(_shares.value), "kind": _order_kind(), "limit": snappedf(_limit.value, 0.01),
			"validity": "tag" if _validity.selected == 0 else "gtc"}
	act("order", p, _result)


func refresh() -> void:
	var s := _stock()
	if s == null:
		return
	var w := world()
	var c := s.company
	_title.text = c.name
	_sub.text = "%s · %s%s" % [s.ticker, c.industry.name, "" if s.listed else " · nicht mehr notiert"]
	_price.text = Money.num(s.price) + " €"
	var n := s.closes.size()
	var chg := 0.0
	if n >= 2:
		chg = (s.closes[n - 1] / s.closes[n - 2] - 1.0) * 100.0
	UI.set_val(_chg, UI.signed_pct(chg), UITheme.sign_color(chg))
	var p := player()
	var held := p.shares_held(ticker)
	if held > 0:
		var basis := p.cost_basis(ticker)
		var val := p.position_value(w, ticker)
		_holding.text = "Im Depot: %d Stück · Einstand %s · Wert %s (%s)" % [held, Money.fmt(basis), Money.fmt(val), UI.signed_money(val - basis)]
	else:
		_holding.text = "Nicht im Depot. Girokonto: %s" % Money.fmt(p.giro)
	if not needs_rebuild():
		return
	_update_chart()
	_update_preview()

	# Kennzahlen aus veröffentlichten Berichten
	var pub := s.published
	var k := mini(4, pub.size())
	var rev := 0
	var ni := 0
	var ebit := 0
	for i in range(pub.size() - k, pub.size()):
		rev += int(pub[i]["revenue"])
		ni += int(pub[i]["net_income"])
		ebit += int(pub[i]["ebit"])
	var last: Dictionary = pub[-1] if not pub.is_empty() else {}
	_kv["Marktkapitalisierung"].text = Money.fmt_big(s.market_cap())
	var e := s.normalized_earnings()
	_kv["KGV (normalisiert)"].text = Money.num(s.market_cap() / e, 1) if e > 0.0 else "–"
	_kv["KBV"].text = Money.num(s.market_cap() / s.book_equity, 2) if s.book_equity > 0.0 else "–"
	var dy := 0.0
	for d in s.dividends:
		if int(d["day"]) > w.calendar.day_index - 366:
			dy += float(d["dps"])
	_kv["Dividendenrendite"].text = Money.pct(dy / s.price * 100.0, 1) if dy > 0.0 else "– (noch keine Dividende)"
	_kv["Umsatz (12 M.)"].text = Money.fmt_big(Money.eur(rev)) if k > 0 else "–"
	UI.set_val(_kv["Gewinn (12 M.)"], Money.fmt_big(Money.eur(ni)) if k > 0 else "–", UITheme.sign_color(float(ni)))
	_kv["EBIT-Marge"].text = Money.pct(float(ebit) / float(rev) * 100.0, 1) if rev > 0 else "–"
	if not last.is_empty():
		var eq := int(last["equity"])
		var assets := int(last["cash"]) + int(last["ppe"]) + int(last["inventory"])
		_kv["Eigenkapitalquote"].text = Money.pct(float(eq) / float(maxi(assets, 1)) * 100.0, 1)
		_kv["Nettoverschuldung"].text = Money.fmt_big(Money.eur(int(last["debt"]) - int(last["cash"])))
		_kv["Mitarbeiter"].text = Money.num(float(int(last["employees"])), 0)
		_kv["Marktanteil"].text = Money.pct(float(last["market_share"]) * 100.0, 1)
	else:
		for key in ["Eigenkapitalquote", "Nettoverschuldung", "Mitarbeiter", "Marktanteil"]:
			_kv[key].text = "noch kein Bericht"
	_kv["Beta"].text = Money.num(s.beta, 2)

	_reports.clear()
	var root := _reports.create_item()
	for i in range(pub.size() - 1, maxi(-1, pub.size() - 9), -1):
		var r: Dictionary = pub[i]
		var rr := int(r["revenue"])
		var nn := int(r["net_income"])
		UI.tree_row(_reports, root, [
			"Q%d %d" % [r["quarter"], r["year"]], Money.fmt_big(Money.eur(rr)), Money.fmt_big(Money.eur(int(r["ebit"]))),
			Money.fmt_big(Money.eur(nn)), Money.num(float(r["eps"])) + " €",
			Money.pct(float(nn) / float(maxi(rr, 1)) * 100.0, 1),
		], [null, null, null, UITheme.sign_color(float(nn))])
