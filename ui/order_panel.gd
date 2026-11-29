class_name OrderPanel
extends PanelContainer
## Ordermaske für jedes Wertpapier: Kauf, Verkauf, Leerverkauf, Eindeckung,
## Limit/Stopp, Gültigkeit, Vorschau mit Gebühren, Kredit und Steuern.

var screen: BaseScreen
var ticker := ""
var _holding: Label
var _side: OptionButton
var _shares: SpinBox
var _kind: OptionButton
var _limit: SpinBox
var _validity: OptionButton
var _preview: Label
var _result: Label


func _init() -> void:
	custom_minimum_size.x = 380
	size_flags_horizontal = Control.SIZE_FILL
	var ob := UI.vbox(6)
	add_child(ob)
	ob.add_child(UI.label("ORDER", 12, UITheme.MUTED))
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
	_shares = UI.spin(1, 100000000, 1, 1)
	sh.add_child(_shares)
	sh.add_child(UI.button("Max", _set_max))
	g.add_child(sh)
	g.add_child(UI.muted("Ordertyp"))
	_kind = UI.option(["Bestens / Billigst", "Limit", "Stopp"])
	g.add_child(_kind)
	g.add_child(UI.muted("Limit / Stopp"))
	_limit = UI.spin(0.01, 10000000, 0.01, 1, " €")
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
		c.item_selected.connect(func(_i: int) -> void: update_preview())
	_shares.value_changed.connect(func(_v: float) -> void: update_preview())
	_limit.value_changed.connect(func(_v: float) -> void: update_preview())


func _w() -> GameWorld:
	return screen.world()


func _inst() -> Instrument:
	return _w().instrument(ticker)


func set_ticker(t: String) -> void:
	if t == ticker:
		return
	ticker = t
	_result.text = ""
	var s := _inst()
	if s == null:
		return
	var step := 0.0001 if s.price < 1.0 else 0.01
	_limit.step = step
	_limit.min_value = step
	_limit.value = snappedf(s.price, step)
	_shares.value = 1
	_side.selected = 0


func _set_max() -> void:
	var s := _inst()
	if s == null or not s.listed:
		return
	var p := screen.player()
	if _side.selected == 1:
		_shares.value = maxi(1, p.shares_held(ticker))
	elif p.shorts.has(ticker):
		_shares.value = int(p.shorts[ticker]["shares"])
	else:
		var px := s.price * (1.0 + s.half_spread() * 2.0 + 0.01)
		var n := int(Money.eur(maxi(p.giro, 0)) / px)
		while n > 0 and Money.c(px * n) + p.trade_fee(s, px * n, true) > p.giro:
			n -= 1
		_shares.value = maxi(1, n)
	update_preview()


func update_holding() -> void:
	var w := _w()
	var p := screen.player()
	var held := p.shares_held(ticker)
	if held > 0:
		var basis := p.cost_basis(ticker)
		var val := p.position_value(w, ticker)
		_holding.text = "Im Depot: %s Stück · Einstand %s · Wert %s (%s)" % [Money.num(float(held), 0), Money.fmt(basis), Money.fmt(val), UI.signed_money(val - basis)]
	elif p.shorts.has(ticker):
		var sh: Dictionary = p.shorts[ticker]
		var s := _inst()
		var cur := Money.c(int(sh["shares"]) * s.price)
		_holding.text = "Leerverkauft: %d Stück · Erlös %s · aktueller Wert %s (%s)" % [int(sh["shares"]), Money.fmt(int(sh["proceeds"])), Money.fmt(cur), UI.signed_money(int(sh["proceeds"]) - cur)]
	else:
		_holding.text = "Nicht im Depot. Girokonto: %s" % Money.fmt(p.giro)


func update_preview() -> void:
	var s := _inst()
	if s == null or not s.listed:
		_preview.text = "Dieses Wertpapier wird nicht mehr gehandelt."
		return
	var w := _w()
	var p := screen.player()
	var side := "buy" if _side.selected == 0 else "sell"
	_limit.editable = _kind.selected != 0
	var pv := p.preview_order(w, ticker, side, int(_shares.value))
	if pv.is_empty():
		_preview.text = ""
		return
	var dec := 4 if s.price < 1.0 else 2
	var lines: Array[String] = []
	var q := s.quote()
	lines.append("Geld %s · Brief %s (Spanne %s)" % [Money.num(q["bid"], dec), Money.num(q["ask"], dec), Money.pct(q["spread_pct"])])
	lines.append("Erwarteter Kurs: %s €   Volumen: %s" % [Money.num(pv["price"], dec), Money.fmt(pv["value"])])
	if s.kind == "anleihe":
		var b: BondInstrument = s
		lines.append("Kurs inkl. Stückzinsen (%s € je Stück); Nennwert 100 € je Stück." % Money.num(b.accrued(w.calendar.day_index)))
	var venue := "Kryptobörse" if s.kind == "krypto" else str(p.broker()["name"])
	lines.append("Gebühr (%s): %s" % [venue, Money.fmt(pv["fee"])])
	match str(pv["mode"]):
		"buy":
			lines.append("Gesamt: %s   (Girokonto: %s)" % [Money.fmt(pv["total"]), Money.fmt(p.giro)])
			if int(pv["margin_needed"]) > 0:
				if p.margin_enabled:
					lines.append("Davon auf Wertpapierkredit: %s (Zins %s)" % [Money.fmt(pv["margin_needed"]), Money.pct(p.margin_rate(w))])
				else:
					lines.append("Achtung: Das Guthaben reicht nicht.")
		"sell":
			lines.append("Ergebnis vor Steuern: %s" % UI.signed_money(pv["gain"]))
			if str(pv["tax_note"]) != "":
				lines.append(str(pv["tax_note"]))
			else:
				lines.append("Geschätzte Steuer: %s   Erlös: %s" % [Money.fmt(pv["tax_est"]), Money.fmt(int(pv["total"]) - int(pv["tax_est"]))])
		"short":
			lines.append("LEERVERKAUF: Du verkaufst geliehene Stücke. Der Erlös (%s) bleibt als Sicherheit gesperrt, Leihgebühr %s p. a. Verluste sind unbegrenzt." % [
					Money.fmt(pv["total"]), Money.pct(p.borrow_fee_rate(s) * 100.0, 1)])
		"cover":
			lines.append("EINDECKUNG des Leerverkaufs: Ergebnis %s, geschätzte Steuer %s" % [UI.signed_money(pv["gain"]), Money.fmt(pv["tax_est"])])
	if float(pv["impact_pct"]) > 0.2:
		lines.append("Hinweis: Die Order bewegt den Kurs um ca. %s." % Money.pct(pv["impact_pct"]))
	if not w.calendar.is_trading_day() and not s.trades_daily:
		lines.append("Heute ist kein Handelstag – die Order wird am nächsten Handelstag geprüft.")
	_preview.text = "\n".join(lines)


func _submit() -> void:
	var s := _inst()
	var step := 0.0001 if s != null and s.price < 1.0 else 0.01
	var o := {"ticker": ticker, "side": "buy" if _side.selected == 0 else "sell",
			"shares": int(_shares.value), "kind": ["market", "limit", "stop"][_kind.selected],
			"limit": snappedf(_limit.value, step), "validity": "tag" if _validity.selected == 0 else "gtc"}
	screen.act("order", o, _result)


## Für Tests: Stückzahl setzen und Order aufgeben
func submit_for_test(shares: int) -> String:
	_shares.value = shares
	update_preview()
	_submit()
	return _result.text
