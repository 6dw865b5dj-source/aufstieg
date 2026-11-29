class_name CompanyScreen
extends BaseScreen
## Firmenprofil: Kurschart, Ordermaske, Kennzahlen, Analysten und Quartalsberichte.

var ticker := ""
var _title: Label
var _sub: Label
var _price: Label
var _chg: Label
var _chart: ChartCard
var _order: OrderPanel
var _kv: Dictionary
var _an: Dictionary
var _reports: Tree


func set_ticker(t: String) -> void:
	ticker = t
	if _order != null:
		_order.set_ticker(t)
		_chart.set_instrument(_stock())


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
	_chart = ChartCard.new()
	top.add_child(_chart)
	_order = OrderPanel.new()
	_order.screen = self
	top.add_child(_order)

	var mid := UI.hbox(12)
	add_child(mid)
	var kc := UI.card("Kennzahlen")
	kc.size_flags_stretch_ratio = 2.0
	mid.add_child(kc)
	_kv = UI.kv(UI.body(kc), ["Marktkapitalisierung", "KGV (normalisiert)", "KBV", "Dividendenrendite",
			"Umsatz (12 M.)", "Gewinn (12 M.)", "EBIT-Marge", "Eigenkapitalquote", "Nettoverschuldung",
			"Mitarbeiter", "Marktanteil", "Beta"], 2)
	var ac := UI.card("Analysten")
	mid.add_child(ac)
	_an = UI.kv(UI.body(ac), ["Empfehlung", "Kursziel (Ø)", "Potenzial", "Kaufen / Halten / Verkaufen", "Abdeckung"], 1)
	var hint := UI.muted("Analysten liegen oft daneben – jeder schätzt den fairen Wert mit eigenem Fehler.", 12)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.body(ac).add_child(hint)

	var rc := UI.card("Quartalsberichte")
	add_child(rc)
	_reports = UI.tree(["Quartal", "Umsatz", "EBIT", "Gewinn", "Gewinn/Aktie", "Marge"], [90, 0, 120, 120, 110, 80], 1)
	_reports.custom_minimum_size.y = 290
	UI.body(rc).add_child(_reports)
	if ticker != "":
		set_ticker(ticker)


func refresh() -> void:
	var s := _stock()
	if s == null:
		return
	var w := world()
	var c := s.company
	_title.text = c.name
	_sub.text = "%s · %s%s" % [s.ticker, c.industry.name, "" if s.listed else " · nicht mehr notiert"]
	_price.text = Money.num(s.price) + " €"
	var chg := s.day_change_pct()
	UI.set_val(_chg, UI.signed_pct(chg), UITheme.sign_color(chg))
	_order.update_holding()
	if not needs_rebuild():
		return
	_chart.set_instrument(s)
	_order.update_preview()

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

	var rating := s.analyst_rating()
	var rc := UITheme.TEXT
	if rating == "Kaufen":
		rc = UITheme.GREEN
	elif rating == "Verkaufen":
		rc = UITheme.RED
	UI.set_val(_an["Empfehlung"], rating, rc)
	_an["Kursziel (Ø)"].text = Money.num(s.analyst_target) + " €" if s.analyst_count > 0 else "–"
	var pot := (s.analyst_target / s.price - 1.0) * 100.0 if s.analyst_count > 0 else 0.0
	UI.set_val(_an["Potenzial"], UI.signed_pct(pot, 1), UITheme.sign_color(pot))
	_an["Kaufen / Halten / Verkaufen"].text = "%d / %d / %d" % [s.analyst_votes[0], s.analyst_votes[1], s.analyst_votes[2]]
	_an["Abdeckung"].text = "%d Analysten" % s.analyst_count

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
