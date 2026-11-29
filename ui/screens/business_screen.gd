class_name BusinessScreen
extends BaseScreen
## Gewerbe (Ebene 2): Gründung mit Businessplan, Geschäftskonto, Betriebe mit Steuerung
## (Preis, Marketing, Personal, Modernisierung), Steuern des Einzelunternehmens.

var _sub: Label
var _result: Label
# Gründung
var _found_card: PanelContainer
var _type: OptionButton
var _city: OptionButton
var _types: Array[String] = []
var _loan: SpinBox
var _staff_cb: CheckBox
var _desc: Label
var _plan: Dictionary
var _verdict: Label
var _found_btn: Button
var _compare: Tree
# Konto und Steuern
var _acct_card: PanelContainer
var _acct: Dictionary
var _amount: SpinBox
var _draw_amount: SpinBox
var _tax_card: PanelContainer
var _tax: Dictionary
# Betriebe
var _list_card: PanelContainer
var _list: Tree
var _det_card: PanelContainer
var _det_title: Label
var _det: Dictionary
var _chart: LineChart
var _price: SpinBox
var _mkt: SpinBox
var _upgrade_btn: Button
var _owner_btn: Button
var _rehire: CheckBox
var _staff: Tree
var _sel := -1
var _rebuilding := false
var _plan_key := ""
var _plan_day := -1


func build() -> void:
	_sub = title("Gewerbe")
	_result = UI.label("", 14)
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_result)

	# --- Geschäftskonto und Steuern
	var r1 := UI.hbox(12)
	add_child(r1)
	_acct_card = UI.card("Geschäftskonto")
	r1.add_child(_acct_card)
	var ab := UI.body(_acct_card)
	_acct = UI.kv(ab, ["Guthaben", "Kontokorrentrahmen", "Gründerkredit", "Rate", "Eigenkapital Unternehmen", "Gewinn letzter Monat",
			"Dauerauftrag Entnahme"], 1)
	var ah := UI.hbox(6)
	ab.add_child(ah)
	_amount = UI.spin(100, 100000000, 100, 1000, " €")
	ah.add_child(_amount)
	ah.add_child(UI.button("Einlage", func() -> void: act("biz_deposit", {"amount": _amount.value}, _result)))
	ah.add_child(UI.button("Entnahme", func() -> void: act("biz_draw", {"amount": _amount.value}, _result)))
	ah.add_child(UI.button("Kredit tilgen", func() -> void: act("biz_repay", {"amount": _amount.value}, _result)))
	var dh := UI.hbox(6)
	ab.add_child(dh)
	dh.add_child(UI.muted("Monatliche Entnahme"))
	_draw_amount = UI.spin(0, 1000000, 50, 0, " €")
	dh.add_child(_draw_amount)
	dh.add_child(UI.button("Dauerauftrag setzen", func() -> void: act("biz_auto_draw", {"amount": _draw_amount.value}, _result)))
	var ai := UI.muted("Als Einzelunternehmer haftest du privat: Reicht das Geschäftskonto samt Kontokorrent nicht, wird dein Girokonto belastet. Von Entnahmen lebst du, wenn du keinen Job mehr hast.", 12)
	ai.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ab.add_child(ai)
	_tax_card = UI.card("Steuern des Gewerbes")
	r1.add_child(_tax_card)
	_tax = UI.kv(UI.body(_tax_card), ["Umsatzsteuer", "USt-Zahllast Quartal", "Umsatz dieses Jahr", "EÜR: Einnahmen", "EÜR: Ausgaben",
			"EÜR: Abschreibungen", "EÜR: Gewinn bisher", "Gewerbesteuer (Schätzung)", "ESt-Vorauszahlung", "Letzter Bescheid"], 1)

	# --- Betriebe
	_list_card = UI.card("Deine Betriebe")
	add_child(_list_card)
	_list = UI.tree(["Betrieb", "Kunden", "Nachfrage", "Umsatz", "Gewinn", "Gewinn 12 M.", "Ruf", "Personal", "Abdeckung"],
			[0, 90, 90, 120, 120, 120, 70, 80, 90], 1)
	_list.item_selected.connect(func() -> void:
		if _rebuilding:
			return
		var it := _list.get_selected()
		if it != null:
			_sel = int(it.get_metadata(0))
			_update_detail(true))
	UI.body(_list_card).add_child(_list)

	_det_card = UI.card("Betrieb steuern")
	add_child(_det_card)
	var db := UI.body(_det_card)
	_det_title = UI.label("", 17)
	db.add_child(_det_title)
	var dh2 := UI.hbox(16)
	db.add_child(dh2)
	var dl := UI.vbox(6)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dh2.add_child(dl)
	_det = UI.kv(dl, ["Kunden / Nachfrage", "Kapazität (Personal)", "Öffnungszeiten abgedeckt", "Ruf", "Qualität (Ausstattung + Personal)",
			"Ausstattung", "Wettbewerb", "Umsatz netto", "Wareneinsatz", "Personal", "Miete", "Sonstiges", "Abschreibung", "Gewinn",
			"Verkaufswert"], 1)
	var dr := UI.vbox(6)
	dr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dr.size_flags_stretch_ratio = 1.4
	dh2.add_child(dr)
	dr.add_child(UI.muted("Gewinn je Monat", 12))
	_chart = LineChart.new()
	_chart.decimals = 0
	_chart.suffix = " €"
	_chart.custom_minimum_size.y = 200
	dr.add_child(_chart)
	var g := GridContainer.new()
	g.columns = 3
	dr.add_child(g)
	g.add_child(UI.muted("Preisniveau"))
	_price = UI.spin(70, 150, 5, 100, " %")
	g.add_child(_price)
	g.add_child(UI.button("Übernehmen", func() -> void: act("biz_price", {"id": _sel, "level": _price.value / 100.0}, _result)))
	g.add_child(UI.muted("Marketing / Monat"))
	_mkt = UI.spin(0, 100000, 50, 0, " €")
	g.add_child(_mkt)
	g.add_child(UI.button("Übernehmen", func() -> void: act("biz_marketing", {"id": _sel, "amount": _mkt.value}, _result)))
	var bh := UI.hbox(8)
	dr.add_child(bh)
	_upgrade_btn = UI.button("Modernisieren", func() -> void: act("biz_upgrade", {"id": _sel}, _result))
	bh.add_child(_upgrade_btn)
	_owner_btn = UI.button("Hier selbst mitarbeiten", func() -> void: act("biz_owner", {"id": _sel}, _result))
	bh.add_child(_owner_btn)
	bh.add_child(UI.button("Verkaufen …", _confirm.bind(false)))
	bh.add_child(UI.button("Schließen …", _confirm.bind(true)))
	db.add_child(UI.label("PERSONAL", 12, UITheme.MUTED))
	_staff = UI.tree(["Nr.", "Stelle", "Stunden/Monat", "Lohn/Std.", "Kosten/Monat", "Eignung", "seit"], [50, 0, 120, 100, 120, 90, 100])
	db.add_child(_staff)
	var sh := UI.hbox(8)
	db.add_child(sh)
	for k in Business.KINDS:
		sh.add_child(UI.button("+ " + str(Business.KIND_NAMES[k]), func() -> void: act("biz_hire", {"id": _sel, "kind": k}, _result)))
	sh.add_child(UI.button("Markierte Kraft kündigen", func() -> void:
		var it := _staff.get_selected()
		if it == null:
			UI.set_val(_result, "Bitte zuerst eine Kraft in der Tabelle markieren.", UITheme.YELLOW)
			return
		act("biz_fire", {"id": _sel, "staff": int(it.get_metadata(0))}, _result)))
	_rehire = CheckBox.new()
	_rehire.text = "Kündigungen automatisch nachbesetzen"
	_rehire.toggled.connect(func(on: bool) -> void:
		if not _rebuilding:
			act("biz_auto_rehire", {"id": _sel, "on": on}, _result))
	sh.add_child(_rehire)
	_det_card.visible = false

	# --- Gründung
	_found_card = UI.card("Gründen")
	add_child(_found_card)
	var fb := UI.body(_found_card)
	var fh := UI.hbox(8)
	fb.add_child(fh)
	fh.add_child(UI.muted("Geschäftsidee"))
	_type = OptionButton.new()
	for k in player().biz.cfg["types"].keys():
		_types.append(str(k))
		_type.add_item(str(player().biz.cfg["types"][k]["name"]))
	fh.add_child(_type)
	fh.add_child(UI.muted("Stadt"))
	_city = UI.option(world().real_estate.city_ids.map(func(id: String) -> String: return world().real_estate.city_name(id)))
	_city.selected = 2
	fh.add_child(_city)
	fh.add_child(UI.muted("Gründerkredit"))
	_loan = UI.spin(0, 125000, 1000, 0, " €")
	fh.add_child(_loan)
	_staff_cb = CheckBox.new()
	_staff_cb.text = "Personal laut Plan einstellen"
	_staff_cb.button_pressed = true
	fh.add_child(_staff_cb)
	_desc = UI.muted("", 13)
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fb.add_child(_desc)
	var ph := UI.hbox(24)
	fb.add_child(ph)
	var pl := UI.vbox(6)
	pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph.add_child(pl)
	_plan = UI.kv(pl, ["Einrichtung", "Warenbestand", "Gebühren und Erlaubnisse", "Anlaufreserve (3 Monate)", "Investitionsbedarf",
			"davon Eigenkapital"], 1)
	var pr := UI.vbox(6)
	pr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph.add_child(pr)
	_plan2_init(pr)
	_verdict = UI.label("", 14)
	_verdict.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fb.add_child(_verdict)
	_found_btn = UI.button("Gewerbe anmelden und gründen", func() -> void:
		var r := act("biz_found", {"type": _types[_type.selected], "city": world().real_estate.city_ids[_city.selected],
				"loan": _loan.value, "staff": _staff_cb.button_pressed}, _result)
		if r.get("ok", false):
			_sel = player().biz.businesses[-1].id
			_plan_key = "")
	fb.add_child(_found_btn)
	fb.add_child(UI.label("ALLE IDEEN IN DIESER STADT (PROGNOSE OHNE KREDIT)", 12, UITheme.MUTED))
	_compare = UI.tree(["Geschäftsidee", "Investition", "Personal", "Gewinn Jahr 1", "Gewinn Jahr 3"], [0, 130, 260, 130, 130], 1)
	_compare.custom_minimum_size.y = 40 + 5 * 33
	fb.add_child(_compare)
	for c in [_type, _city]:
		var ob: OptionButton = c
		ob.item_selected.connect(func(_i: int) -> void: _update_plan(true))
	_loan.value_changed.connect(func(_v: float) -> void: _update_plan(false))


var _plan2: Dictionary


func _plan2_init(parent: Control) -> void:
	_plan2 = UI.kv(parent, ["Personalvorschlag", "Personalkosten / Monat", "Deine Arbeitszeit", "Umsatz Jahr 1", "Gewinn Jahr 1",
			"Umsatz Jahr 3", "Gewinn Jahr 3", "Kredit: Zins", "Kredit: Rate"], 1)


func _confirm(close: bool) -> void:
	var p := player()
	var b := p.biz.find(_sel)
	if b == null:
		return
	var w := world()
	var d := ConfirmationDialog.new()
	if close:
		d.title = "Betrieb schließen?"
		d.dialog_text = "Einrichtung und Ware werden verwertet (ca. %s), das Personal erhält einen Monatslohn als Abfindung.\nWirklich schließen?" % \
				Money.fmt(roundi(b.equipment_book() * 0.25) + roundi(b.stock * 0.5))
		d.ok_button_text = "Schließen"
	else:
		d.title = "Betrieb verkaufen?"
		d.dialog_text = "Ein Käufer zahlt %s (3 × Gewinn nach Unternehmerlohn plus Substanz). Das Personal wird übernommen.\nWirklich verkaufen?" % \
				Money.fmt(p.biz.sale_value(w, p, b))
		d.ok_button_text = "Verkaufen"
	d.cancel_button_text = "Abbrechen"
	add_child(d)
	d.confirmed.connect(func() -> void:
		act("biz_close" if close else "biz_sell", {"id": _sel}, _result)
		d.queue_free())
	d.canceled.connect(d.queue_free)
	d.popup_centered()


func _update_plan(full: bool) -> void:
	var w := world()
	var p := player()
	var e := p.biz
	var type := _types[_type.selected]
	var city := w.real_estate.city_ids[_city.selected]
	var t := Business.td(e.cfg, type)
	var cc := e.city_cfg(city)
	_desc.text = "%s  Miete hier ca. %s, Hebesatz %d %%%s." % [str(t["desc"]),
			Money.fmt(Money.c(float(t["rent"]) * float(cc["rent"]) * w.macro.cpi)), int(cc["hebesatz"]),
			(", " + str(t["permit_name"]) + " nötig") if str(t["permit_name"]) != "" else ""]
	var off := e.founding_offer(w, p, type, city, Money.c(_loan.value))
	var fc: Dictionary = off["forecast"]
	var inv: Dictionary = off["inv"]
	_plan["Einrichtung"].text = Money.fmt(int(inv["equipment"]))
	_plan["Warenbestand"].text = Money.fmt(int(inv["stock"]))
	_plan["Gebühren und Erlaubnisse"].text = Money.fmt(int(inv["permit"]))
	_plan["Anlaufreserve (3 Monate)"].text = Money.fmt(int(inv["reserve"]))
	_plan["Investitionsbedarf"].text = Money.fmt(int(inv["total"]))
	UI.set_val(_plan["davon Eigenkapital"], Money.fmt(int(off["own"])), UITheme.RED if int(off["own"]) > p.giro else UITheme.TEXT)
	_plan2["Personalvorschlag"].text = str(fc["staff_text"])
	_plan2["Personalkosten / Monat"].text = Money.fmt(int(fc["wages"]))
	_plan2["Deine Arbeitszeit"].text = ("%d Std./Monat (%s)" % [roundi(e.owner_hours(p)), "nebenberuflich" if p.employed else "Vollzeit"]) \
			if bool(fc["owner_works"]) else "arbeitet in einem anderen Betrieb"
	var y1: Dictionary = fc["y1"]
	var y3: Dictionary = fc["y3"]
	_plan2["Umsatz Jahr 1"].text = Money.fmt(int(y1["revenue"]))
	UI.set_val(_plan2["Gewinn Jahr 1"], Money.fmt(int(y1["profit"])), UITheme.sign_color(float(int(y1["profit"]))))
	_plan2["Umsatz Jahr 3"].text = Money.fmt(int(y3["revenue"]))
	UI.set_val(_plan2["Gewinn Jahr 3"], Money.fmt(int(y3["profit"])), UITheme.sign_color(float(int(y3["profit"]))))
	_plan2["Kredit: Zins"].text = Money.pct(float(off["rate"])) if float(off["rate"]) > 0.0 else "–"
	_plan2["Kredit: Rate"].text = "%s (2 Jahre), danach %s" % [Money.fmt(int(off["payment_grace"])), Money.fmt(int(off["payment"]))] if int(off["payment"]) > 0 else "–"
	UI.set_val(_verdict, str(off["msg"]) + "  Prognose: Durchschnittswerte ohne Zufallsereignisse – vor Steuern und vor deinem eigenen Lebensunterhalt.",
			UITheme.GREEN if off["ok"] else UITheme.YELLOW)
	_found_btn.text = "Weiteren Betrieb gründen" if e.registered else "Gewerbe anmelden und gründen"
	if not full:
		return
	_compare.clear()
	var root := _compare.create_item()
	for k in _types:
		var f2 := e.forecast(w, p, k, city)
		var a1 := int(f2["y1"]["profit"])
		var a3 := int(f2["y3"]["profit"])
		UI.tree_row(_compare, root, [str(e.cfg["types"][k]["name"]), Money.fmt(int(f2["inv"]["total"])), str(f2["staff_text"]),
				Money.fmt(a1), Money.fmt(a3)], [null, null, null, UITheme.sign_color(float(a1)), UITheme.sign_color(float(a3))])


func _update_detail(reset_inputs: bool = false) -> void:
	var w := world()
	var p := player()
	var e := p.biz
	var b := e.find(_sel)
	_det_card.visible = b != null
	if b == null:
		return
	_rebuilding = true
	var cn := w.real_estate.city_name(b.city)
	_det_title.text = b.title(e.cfg, cn) + (" – du arbeitest hier mit" if b.owner_works else "")
	var r := b.last
	if r.is_empty():
		for k in _det.keys():
			_det[k].text = "–"
		_det["Ausstattung"].text = "%d %%" % roundi(b.quality * 100.0)
		_det["Ruf"].text = "%d %%" % roundi(b.rep * 100.0)
		_det["Verkaufswert"].text = "erst nach 6 Monaten"
	else:
		_det["Kunden / Nachfrage"].text = "%s / %s" % [Money.num(float(r["served"]), 0), Money.num(float(r["demand"]), 0)]
		var cap := float(r["capacity"])
		UI.set_val(_det["Kapazität (Personal)"], Money.num(cap, 0) + " (%d Std.)" % roundi(float(r["hours"])),
				UITheme.YELLOW if float(r["served"]) >= cap * 0.99 else UITheme.TEXT)
		var cov := float(r["coverage"])
		UI.set_val(_det["Öffnungszeiten abgedeckt"], "%d %%" % roundi(cov * 100.0), UITheme.YELLOW if cov < 0.95 else UITheme.TEXT)
		_det["Ruf"].text = "%d %%" % roundi(b.rep * 100.0)
		_det["Qualität (Ausstattung + Personal)"].text = "%d %%" % roundi(float(r["quality"]) * 100.0)
		UI.set_val(_det["Ausstattung"], "%d %%" % roundi(b.quality * 100.0), UITheme.YELLOW if b.quality < 0.45 else UITheme.TEXT)
		_det["Wettbewerb"].text = "normal" if absf(b.comp - 1.0) < 0.03 else ("mehr Konkurrenz (%d %%)" % roundi(b.comp * 100.0) if b.comp < 1.0 else "weniger Konkurrenz")
		_det["Umsatz netto"].text = Money.fmt(int(r["revenue"]))
		_det["Wareneinsatz"].text = Money.fmt(-int(r["cogs"]))
		_det["Personal"].text = Money.fmt(-int(r["wages"]))
		_det["Miete"].text = Money.fmt(-int(r["rent"]))
		_det["Sonstiges"].text = Money.fmt(-int(r["other"]) + int(r["events"]))
		_det["Abschreibung"].text = Money.fmt(-int(r["afa"]))
		UI.set_val(_det["Gewinn"], Money.fmt(int(r["profit"])), UITheme.sign_color(float(int(r["profit"]))))
		_det["Verkaufswert"].text = Money.fmt(e.sale_value(w, p, b)) if b.months >= 6 else "erst nach 6 Monaten"
	_upgrade_btn.text = "Modernisieren (%s)" % Money.fmt(e.upgrade_cost(w, b))
	_upgrade_btn.disabled = b.quality >= 0.95
	_owner_btn.disabled = b.owner_works
	_rehire.button_pressed = b.auto_rehire
	if reset_inputs:
		_price.value = b.price_level * 100.0
		_mkt.value = b.marketing
	_rebuilding = false


func refresh() -> void:
	var w := world()
	var p := player()
	var e := p.biz
	var key := "%d|%d|%d|%d|%d" % [_type.selected, _city.selected, e.businesses.size(), int(e.registered), int(p.employed)]
	if key != _plan_key:
		_plan_key = key
		_plan_day = w.calendar.day_index
		_update_plan(true)
	elif _plan_day != w.calendar.day_index:
		_plan_day = w.calendar.day_index
		_update_plan(false)
	if not e.registered:
		_sub.text = "Noch kein Gewerbe angemeldet · Gewerbeanmeldung 30 €"
		for c in [_acct_card, _tax_card, _list_card, _det_card]:
			var cc: Control = c
			cc.visible = false
		return
	_acct_card.visible = true
	_tax_card.visible = true
	_list_card.visible = true
	_sub.text = "Einzelunternehmen seit %s · %s · %s" % [SimCalendar.date_str(e.registered_day),
			"Kleinunternehmer (keine USt)" if e.kleinunternehmer else "Regelbesteuerung (USt)", "nebenberuflich" if p.employed else "hauptberuflich"]
	_update_detail()
	if not needs_rebuild():
		return
	UI.set_val(_acct["Guthaben"], Money.fmt(e.cash), UITheme.RED if e.cash < 0 else UITheme.TEXT)
	_acct["Kontokorrentrahmen"].text = "%s (%s Zins)" % [Money.fmt(e.overdraft_limit()), Money.pct(e.overdraft_rate(w))]
	if e.loans.is_empty():
		_acct["Gründerkredit"].text = "–"
		_acct["Rate"].text = "–"
	else:
		var l: Dictionary = e.loans[0]
		_acct["Gründerkredit"].text = "%s zu %s" % [Money.fmt(int(l["balance"])), Money.pct(float(l["rate"]))]
		_acct["Rate"].text = ("nur Zinsen (noch %d Monate)" % int(l["grace"])) if int(l["grace"]) > 0 else Money.fmt(int(l["payment"]))
	_acct["Eigenkapital Unternehmen"].text = Money.fmt(e.equity())
	var lp := int(e.last_month.get("profit", 0))
	UI.set_val(_acct["Gewinn letzter Monat"], Money.fmt(lp) if not e.last_month.is_empty() else "–", UITheme.sign_color(float(lp)))
	_acct["Dauerauftrag Entnahme"].text = Money.fmt(e.monthly_draw) if e.monthly_draw > 0 else "keiner"
	# Steuern
	var tx: Dictionary = e.cfg["tax"]
	_tax["Umsatzsteuer"].text = "Kleinunternehmer" if e.kleinunternehmer else "19 % / 7 % mit Vorsteuerabzug"
	_tax["USt-Zahllast Quartal"].text = Money.fmt(e.vat_due)
	var lim := float(tx["small_business_prev"]) if w.calendar.year == e.founding_year else float(tx["small_business_current"])
	_tax["Umsatz dieses Jahr"].text = "%s (Grenze %s)" % [Money.fmt(e.revenue_year), Money.fmt(Money.c(lim))] if e.kleinunternehmer else Money.fmt(e.revenue_year)
	var ex := int(e.eur["cogs"]) + int(e.eur["wages"]) + int(e.eur["rent"]) + int(e.eur["other"]) + int(e.eur["interest"])
	_tax["EÜR: Einnahmen"].text = Money.fmt(int(e.eur["revenue"]) + int(e.eur["gains"]) + maxi(0, int(e.eur["events"])))
	_tax["EÜR: Ausgaben"].text = Money.fmt(-ex - mini(0, int(e.eur["events"])))
	_tax["EÜR: Abschreibungen"].text = Money.fmt(-int(e.eur["afa"]))
	var pr := Enterprise.eur_profit(e.eur)
	UI.set_val(_tax["EÜR: Gewinn bisher"], Money.fmt(pr), UITheme.sign_color(float(pr)))
	var months := w.calendar.month - 1
	var est := Money.eur(pr) * 12.0 / maxf(1.0, float(months))
	var hs := 400.0
	if not e.businesses.is_empty():
		hs = float(e.city_cfg(e.businesses[0].city)["hebesatz"])
	var gew := floorf(maxf(0.0, est - float(tx["trade_tax_allowance"])) / 100.0) * 100.0 * float(tx["trade_tax_index"]) * hs / 100.0
	_tax["Gewerbesteuer (Schätzung)"].text = "%s fürs Jahr (Freibetrag 24.500 €)" % Money.fmt(Money.c(gew))
	_tax["ESt-Vorauszahlung"].text = "%s je Quartal" % Money.fmt(p.est_prepay) if p.est_prepay > 0 else "keine"
	var a := p.last_assessment
	if a.has("business"):
		var due := int(a["due"])
		UI.set_val(_tax["Letzter Bescheid"], "%d: GewSt %s, ESt %s %s" % [int(a["year"]), Money.fmt(int(a["gewst"])),
				"Erstattung" if due < 0 else "Nachzahlung", Money.fmt(absi(due))], UITheme.GREEN if due < 0 else UITheme.TEXT)
	else:
		_tax["Letzter Bescheid"].text = "–"
	# Betriebe
	_rebuilding = true
	_list.clear()
	var root := _list.create_item()
	for b in e.businesses:
		var r := b.last
		var it := UI.tree_row(_list, root, [b.title(e.cfg, w.real_estate.city_name(b.city)) + (" ★" if b.owner_works else ""),
				Money.num(float(r.get("served", 0.0)), 0), Money.num(float(r.get("demand", 0.0)), 0),
				Money.fmt(int(r.get("revenue", 0))), Money.fmt(int(r.get("profit", 0))), Money.fmt(Money.c(b.profit_12m())),
				"%d %%" % roundi(b.rep * 100.0), str(b.staff.size()), "%d %%" % roundi(float(r.get("coverage", 1.0)) * 100.0)],
				[null, null, null, null, UITheme.sign_color(float(int(r.get("profit", 0)))), UITheme.sign_color(b.profit_12m())])
		it.set_metadata(0, b.id)
		if b.id == _sel:
			it.select(0)
	_list.custom_minimum_size.y = 40 + maxi(1, e.businesses.size()) * 33
	if e.find(_sel) == null:
		_sel = e.businesses[0].id if not e.businesses.is_empty() else -1
		_update_detail(true)
	var b2 := e.find(_sel)
	_staff.clear()
	var sroot := _staff.create_item()
	if b2 != null:
		_chart.set_data(b2.hist_profit)
		var mw := e.min_wage(w)
		for st in b2.staff:
			var rate := float(e.cfg["minijob_employer_rate"]) if str(st["kind"]) == "minijob" else float(e.cfg["employer_rate"])
			var wage := mw * float(st["factor"])
			var it2 := UI.tree_row(_staff, sroot, [str(st["id"]), Business.KIND_NAMES[st["kind"]], Money.num(float(st["hours"]), 0),
					Money.num(wage) + " €", Money.fmt(Money.c(float(st["hours"]) * wage * (1.0 + rate))),
					"%d %%" % roundi(float(st["skill"]) * 100.0), UI.date_of(int(st["since"]), true)])
			it2.set_metadata(0, int(st["id"]))
		_staff.custom_minimum_size.y = 40 + maxi(1, b2.staff.size()) * 33
	_rebuilding = false
