class_name RealEstateScreen
extends BaseScreen
## Immobilien: Märkte je Stadt, Bauzinsen, Angebote mit Finanzierungsrechner,
## eigene Objekte mit Verwaltung (Miete, Sanierung, Eigennutzung, Verkauf) und Steuer.

const LEVELS: Array[float] = [0.9, 1.0, 1.1]

var _sub: Label
var _result: Label
var _cities: Tree
var _rates: Dictionary
var _chart: LineChart
var _chart_city: OptionButton
var _listings: Tree
var _buy_card: PanelContainer
var _buy_title: Label
var _buy_info: Dictionary
var _price: SpinBox
var _equity: SpinBox
var _bind: OptionButton
var _tilg: OptionButton
var _offer: Dictionary
var _verdict: Label
var _own: Tree
var _own_card: PanelContainer
var _mgmt_card: PanelContainer
var _mgmt_title: Label
var _mgmt: Dictionary
var _auto: CheckBox
var _level: OptionButton
var _renov_btn: Button
var _self_btn: Button
var _sale_price: SpinBox
var _sale_btn: Button
var _quick_btn: Button
var _repay: SpinBox
var _tax: Dictionary
var _sel_listing := -1
var _sel_prop := -1
var _rebuilding := false


func build() -> void:
	_sub = title("Immobilien")
	_result = UI.label("", 14)
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_result)

	var r1 := UI.hbox(12)
	add_child(r1)
	var mc := UI.card("Märkte")
	mc.size_flags_stretch_ratio = 2.2
	r1.add_child(mc)
	_cities = UI.tree(["Stadt", "Lage", "Preis/m²", "1 Jahr", "Marktmiete", "Mietspiegel", "Bruttorendite", "Leerstand", "Grunderwerbst."],
			[110, 0, 100, 80, 100, 100, 110, 90, 120])
	_cities.custom_minimum_size.y = 4 * 33 + 40
	UI.body(mc).add_child(_cities)
	var rc := UI.card("Bauzinsen (80 % Beleihung)")
	r1.add_child(rc)
	_rates = UI.kv(UI.body(rc), ["5 Jahre fest", "10 Jahre fest", "15 Jahre fest", "20 Jahre fest", "Staatsanleihe 10 J."], 1)
	var ri := UI.muted("Zins steigt mit Beleihungsauslauf und sinkender Bonität. Nach Ende der Zinsbindung gilt der dann aktuelle Zins.", 12)
	ri.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.body(rc).add_child(ri)

	var cc := UI.card("Preisentwicklung je m² (monatlich)")
	add_child(cc)
	_chart_city = UI.option(world().real_estate.city_ids.map(func(id: String) -> String: return world().real_estate.city_name(id)))
	_chart_city.item_selected.connect(func(_i: int) -> void: _update_chart())
	UI.body(cc).add_child(_chart_city)
	_chart = LineChart.new()
	_chart.decimals = 0
	_chart.suffix = " €"
	_chart.custom_minimum_size.y = 200
	UI.body(cc).add_child(_chart)

	var lc := UI.card("Angebote")
	add_child(lc)
	_listings = UI.tree(["Ort", "Objekt", "Fläche", "Baujahr", "Zustand", "Energie", "Vermietet", "Miete/m²", "Kaufpreis", "€/m²", "Rendite", "Makler", "bis"],
			[100, 0, 80, 70, 75, 65, 85, 85, 120, 80, 75, 70, 90])
	_listings.item_selected.connect(func() -> void:
		if _rebuilding:
			return
		var it := _listings.get_selected()
		if it != null:
			_select_listing(int(it.get_metadata(0))))
	UI.body(lc).add_child(_listings)

	_buy_card = UI.card("Kaufen und finanzieren")
	add_child(_buy_card)
	var bb := UI.body(_buy_card)
	_buy_title = UI.label("", 17)
	bb.add_child(_buy_title)
	var bh := UI.hbox(24)
	bb.add_child(bh)
	var bl := UI.vbox(6)
	bl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(bl)
	_buy_info = UI.kv(bl, ["Angebotspreis", "Marktwert (Schätzung)", "Ist-Miete", "Marktmiete", "Kosten/Monat", "Baujahr / AfA"], 1)
	var bm := UI.vbox(6)
	bm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(bm)
	var g := GridContainer.new()
	g.columns = 2
	bm.add_child(g)
	g.add_child(UI.muted("Dein Angebot"))
	_price = UI.spin(1000, 100000000, 1000, 100000, " €")
	g.add_child(_price)
	g.add_child(UI.muted("Eigenkapital"))
	_equity = UI.spin(0, 100000000, 100, 0, " €")
	g.add_child(_equity)
	g.add_child(UI.muted("Zinsbindung"))
	_bind = UI.option(RealEstateMarket.BINDINGS.map(func(b: int) -> String: return "%d Jahre" % b))
	_bind.selected = 1
	g.add_child(_bind)
	g.add_child(UI.muted("Anfangstilgung"))
	_tilg = UI.option(RealEstateMarket.TILGUNG.map(func(t: float) -> String: return "%d %% p. a." % roundi(t)))
	_tilg.selected = 1
	g.add_child(_tilg)
	for c in [_price, _equity]:
		var sb: SpinBox = c
		sb.value_changed.connect(func(_v: float) -> void: _update_offer())
	_bind.item_selected.connect(func(_i: int) -> void: _update_offer())
	_tilg.item_selected.connect(func(_i: int) -> void: _update_offer())
	var br := UI.vbox(6)
	br.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(br)
	_offer = UI.kv(br, ["Grunderwerbsteuer", "Notar und Grundbuch", "Makler", "Gesamtkosten", "Darlehen", "Beleihungsauslauf",
			"Zins", "Rate / Monat", "Cashflow / Monat"], 1)
	_verdict = UI.label("", 14)
	_verdict.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bb.add_child(_verdict)
	bb.add_child(UI.button("Kaufangebot abgeben", func() -> void:
		var r := act("re_buy", {"id": _sel_listing, "price": _price.value, "equity": _equity.value,
				"bind": RealEstateMarket.BINDINGS[_bind.selected], "tilgung": RealEstateMarket.TILGUNG[_tilg.selected]}, _result)
		if r.get("ok", false):
			_sel_listing = -1))
	_buy_card.visible = false

	_own_card = UI.card("Deine Immobilien")
	add_child(_own_card)
	_own = UI.tree(["Objekt", "Nutzung", "Miete/Monat", "Marktwert", "Darlehen", "Zins", "Bindung bis", "Inseriert"],
			[0, 150, 110, 120, 120, 70, 100, 110], 2)
	_own.set_column_expand(1, false)
	_own.item_selected.connect(func() -> void:
		if _rebuilding:
			return
		var it := _own.get_selected()
		if it != null:
			_sel_prop = int(it.get_metadata(0))
			_update_mgmt(true))
	UI.body(_own_card).add_child(_own)

	_mgmt_card = UI.card("Verwaltung")
	add_child(_mgmt_card)
	var mb := UI.body(_mgmt_card)
	_mgmt_title = UI.label("", 17)
	mb.add_child(_mgmt_title)
	_mgmt = UI.kv(mb, ["Marktwert", "Gekauft", "Anschaffungskosten", "Steuerfrei verkaufbar ab", "Nutzung", "Ist-Miete",
			"Mietspiegel", "Marktmiete (neu)", "Zustand / Energie", "Kosten/Monat", "Darlehen", "Rate / Zins",
			"Zinsbindung bis", "Sondertilgung frei", "Vorfälligkeitsentsch.", "AfA bisher"], 2)
	var a1 := UI.hbox(8)
	mb.add_child(a1)
	a1.add_child(UI.button("Miete erhöhen", func() -> void: act("re_rent_up", {"id": _sel_prop}, _result)))
	_auto = CheckBox.new()
	_auto.text = "automatisch durch Hausverwaltung"
	_auto.toggled.connect(func(on: bool) -> void:
		if not _rebuilding:
			act("re_auto_rent", {"id": _sel_prop, "on": on}, _result))
	a1.add_child(_auto)
	a1.add_child(UI.muted("Neuvermietung zu"))
	_level = UI.option(["90 % (schneller, treue Mieter)", "100 % Marktmiete", "110 % (langsamer, riskanter)"])
	_level.item_selected.connect(func(i: int) -> void:
		if not _rebuilding:
			act("re_rent_level", {"id": _sel_prop, "level": LEVELS[i]}, _result))
	a1.add_child(_level)
	var a2 := UI.hbox(8)
	mb.add_child(a2)
	_renov_btn = UI.button("Sanieren", func() -> void: act("re_renovate", {"id": _sel_prop}, _result))
	a2.add_child(_renov_btn)
	_self_btn = UI.button("Selbst einziehen", func() -> void:
		var pr := player().re.find(_sel_prop)
		if pr != null:
			act("re_self_use", {"id": _sel_prop, "on": not pr.self_use}, _result))
	a2.add_child(_self_btn)
	a2.add_child(UI.muted("Sondertilgung"))
	_repay = UI.spin(500, 100000000, 500, 5000, " €")
	a2.add_child(_repay)
	a2.add_child(UI.button("Tilgen", func() -> void: act("re_repay", {"id": _sel_prop, "amount": _repay.value}, _result)))
	var a3 := UI.hbox(8)
	mb.add_child(a3)
	a3.add_child(UI.muted("Verkaufspreis"))
	_sale_price = UI.spin(1000, 100000000, 1000, 100000, " €")
	a3.add_child(_sale_price)
	_sale_btn = UI.button("Inserieren", func() -> void:
		var pr := player().re.find(_sel_prop)
		if pr == null:
			return
		if pr.for_sale > 0:
			act("re_cancel_sale", {"id": _sel_prop}, _result)
		else:
			act("re_sell", {"id": _sel_prop, "price": _sale_price.value}, _result))
	a3.add_child(_sale_btn)
	_quick_btn = UI.button("Sofort an Investor verkaufen", _confirm_quick_sale)
	a3.add_child(_quick_btn)
	_mgmt_card.visible = false

	var tc := UI.card("Steuer: Vermietung und Verpachtung")
	add_child(tc)
	_tax = UI.kv(UI.body(tc), ["Mieteinnahmen", "Schuldzinsen", "Bewirtschaftung, Instandhaltung", "Abschreibung (AfA)",
			"Ergebnis dieses Jahr", "Ergebnis Vorjahr", "Verlustvortrag", "Letzter Steuerbescheid"], 2)
	var ti := UI.muted("Ein Verlust aus Vermietung senkt deine Lohn- und Einkommensteuer (Erstattung im Steuerbescheid). Verkauf innerhalb von 10 Jahren: Gewinn zum persönlichen Steuersatz; bei Eigennutzung im Verkaufsjahr und den zwei Vorjahren steuerfrei.", 12)
	ti.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.body(tc).add_child(ti)


func _confirm_quick_sale() -> void:
	var pr := player().re.find(_sel_prop)
	if pr == null:
		return
	var w := world()
	var price := roundi(w.real_estate.value_of(pr) * RealEstatePortfolio.QUICK_SALE)
	var d := ConfirmationDialog.new()
	d.title = "Sofort verkaufen?"
	d.dialog_text = "Ein Investor kauft sofort für %s (82 %% des Marktwerts).\nVorfälligkeitsentschädigung: %s\nWirklich verkaufen?" % [
			Money.fmt(price), Money.fmt(player().re.prepayment_penalty(w, pr))]
	d.ok_button_text = "Verkaufen"
	d.cancel_button_text = "Abbrechen"
	add_child(d)
	d.confirmed.connect(func() -> void:
		act("re_sell_now", {"id": _sel_prop}, _result)
		d.queue_free())
	d.canceled.connect(d.queue_free)
	d.popup_centered()


func _select_listing(id: int) -> void:
	var w := world()
	var l := w.real_estate.listing(id)
	if l == null:
		return
	_sel_listing = id
	var nk := w.real_estate.purchase_costs(l, l.ask)
	_price.value = Money.eur(l.ask)
	var eq := int(nk["total"]) + roundi(l.ask * 0.2)
	_equity.value = floorf(Money.eur(clampi(eq, 0, maxi(player().giro, 0))) / 100.0) * 100.0
	_update_offer()


func _update_offer() -> void:
	var w := world()
	var m := w.real_estate
	var l := m.listing(_sel_listing)
	_buy_card.visible = l != null
	if l == null:
		return
	var p := player()
	_buy_title.text = l.title(m.types, m.cities) + " – " + l.type_name(m.types)
	_buy_info["Angebotspreis"].text = "%s (%s €/m²)" % [Money.fmt(l.ask), Money.num(Money.eur(l.ask) / l.size, 0)]
	_buy_info["Marktwert (Schätzung)"].text = Money.fmt(m.value_of(l))
	_buy_info["Ist-Miete"].text = ("%s / Monat (%d von %d Einh., %s €/m²)" % [Money.fmt(l.contract_rent_month()), l.occupied, l.units,
			Money.num(l.rent_m2)]) if l.occupied > 0 else "leer"
	_buy_info["Marktmiete"].text = "%s €/m² (neu vermietbar bis %s €/m²)" % [Money.num(m.market_rent_m2(l)), Money.num(m.max_new_rent_m2(l))]
	_buy_info["Kosten/Monat"].text = "ca. %s (Verwaltung, Instandhaltung, Leerstand)" % Money.fmt(p.re.running_costs(w, l))
	_buy_info["Baujahr / AfA"].text = "%d / %s p. a." % [l.year_built, Money.pct(RealEstatePortfolio.afa_rate_for(l.year_built) * 100.0, 1)]
	var off := p.re.finance_offer(w, p, l, Money.c(_price.value), Money.c(_equity.value),
			RealEstateMarket.BINDINGS[_bind.selected], RealEstateMarket.TILGUNG[_tilg.selected])
	var nk: Dictionary = off["costs"]
	_offer["Grunderwerbsteuer"].text = "%s (%s)" % [Money.fmt(int(nk["grest"])), Money.pct(float(m.city(l.city)["grest_pct"]), 1)]
	_offer["Notar und Grundbuch"].text = Money.fmt(int(nk["notar"]))
	_offer["Makler"].text = "%s (%s)" % [Money.fmt(int(nk["makler"])), Money.pct(l.makler_pct)] if l.makler_pct > 0.0 else "provisionsfrei"
	_offer["Gesamtkosten"].text = Money.fmt(int(off["total"]))
	_offer["Darlehen"].text = Money.fmt(int(off["loan"]))
	_offer["Beleihungsauslauf"].text = Money.pct(float(off["ltv"]) * 100.0, 0)
	_offer["Zins"].text = Money.pct(float(off["rate"])) if float(off["rate"]) > 0.0 else "–"
	_offer["Rate / Monat"].text = Money.fmt(int(off["payment"]))
	if off.has("cashflow"):
		var cf := int(off["cashflow"])
		UI.set_val(_offer["Cashflow / Monat"], UI.signed_money(cf) + " (vermietet, vor Steuern)", UITheme.sign_color(float(cf)))
	else:
		UI.set_val(_offer["Cashflow / Monat"], "–")
	var msg := str(off.get("msg", ""))
	if Money.c(_price.value) < l.ask:
		msg += "\nDein Angebot liegt %s unter dem Angebotspreis – der Verkäufer kann ablehnen." % Money.pct((1.0 - Money.c(_price.value) / float(l.ask)) * 100.0, 1)
	UI.set_val(_verdict, msg, UITheme.GREEN if off["ok"] else UITheme.YELLOW)


func _update_mgmt(reset_inputs: bool = false) -> void:
	var w := world()
	var m := w.real_estate
	var p := player()
	var pr := p.re.find(_sel_prop)
	_mgmt_card.visible = pr != null
	if pr == null:
		return
	_rebuilding = true
	var today := w.calendar.day_index
	_mgmt_title.text = pr.title(m.types, m.cities) + " – " + pr.type_name(m.types)
	var val := m.value_of(pr)
	_mgmt["Marktwert"].text = Money.fmt(val)
	_mgmt["Gekauft"].text = "%s für %s" % [SimCalendar.date_str(pr.purchase_day), Money.fmt(pr.purchase_price)]
	_mgmt["Anschaffungskosten"].text = Money.fmt(pr.acq_cost)
	_mgmt["Steuerfrei verkaufbar ab"].text = "jetzt" if p.re.tax_free_sale(w, pr) else SimCalendar.date_str(pr.purchase_day + RealEstatePortfolio.SPECULATION_DAYS)
	_mgmt["Nutzung"].text = _usage(pr, today)
	_mgmt["Ist-Miete"].text = "%s / Monat (%s €/m²)" % [Money.fmt(pr.contract_rent_month()), Money.num(pr.rent_m2)] if pr.occupied > 0 else "–"
	_mgmt["Mietspiegel"].text = "%s €/m²" % Money.num(m.mietspiegel_m2(pr))
	_mgmt["Marktmiete (neu)"].text = "%s €/m² (zulässig %s)" % [Money.num(m.market_rent_m2(pr)), Money.num(m.max_new_rent_m2(pr))]
	_mgmt["Zustand / Energie"].text = "%d %% / %s" % [roundi(pr.condition * 100.0), pr.energy_name()]
	_mgmt["Kosten/Monat"].text = Money.fmt(p.re.running_costs(w, pr))
	_mgmt["AfA bisher"].text = Money.fmt(pr.afa_total)
	if pr.loan.is_empty():
		for k in ["Darlehen", "Rate / Zins", "Zinsbindung bis", "Sondertilgung frei", "Vorfälligkeitsentsch."]:
			_mgmt[k].text = "–"
	else:
		var l := pr.loan
		UI.set_val(_mgmt["Darlehen"], Money.fmt(int(l["balance"]) + int(l["arrears"])), UITheme.RED if int(l["arrears"]) > 0 else UITheme.TEXT)
		_mgmt["Rate / Zins"].text = "%s / %s" % [Money.fmt(int(l["payment"])), Money.pct(float(l["rate"]))]
		_mgmt["Zinsbindung bis"].text = SimCalendar.date_str(int(l["bind_end"]))
		var used := int(l["sonder_used"]) if int(l["sonder_year"]) == w.calendar.year else 0
		var free_any := today - int(l["start_day"]) >= RealEstatePortfolio.SPECULATION_DAYS
		_mgmt["Sondertilgung frei"].text = "unbegrenzt" if free_any else Money.fmt(maxi(0, roundi(int(l["principal"]) * RealEstatePortfolio.SONDER_PCT) - used)) + " (dieses Jahr)"
		_mgmt["Vorfälligkeitsentsch."].text = Money.fmt(p.re.prepayment_penalty(w, pr)) + " bei Verkauf"
	_auto.button_pressed = pr.auto_rent
	_auto.disabled = pr.type == "gewerbe"
	_level.selected = LEVELS.find(pr.rent_level)
	_renov_btn.text = "Sanieren (%s)" % Money.fmt(p.re.renovation_cost(w, pr))
	_renov_btn.disabled = pr.condition >= 0.9 or pr.renovating_until > today
	_self_btn.text = "Ausziehen" if pr.self_use else "Selbst einziehen"
	_self_btn.disabled = pr.type != "wohnung"
	_sale_btn.text = "Inserat zurückziehen" if pr.for_sale > 0 else "Inserieren"
	if reset_inputs:
		_sale_price.value = Money.eur(roundi(val / 100000.0) * 100000)
	_rebuilding = false


func _usage(pr: Property, today: int) -> String:
	if pr.self_use:
		return "Eigenheim"
	var s := "%d von %d vermietet" % [pr.occupied, pr.units] if pr.units > 1 else ("vermietet" if pr.occupied > 0 else "leer")
	if not pr.arrears.is_empty():
		s += ", %d säumig" % pr.arrears.size()
	if pr.renovating_until > today:
		s += ", Sanierung"
	return s


func _update_chart() -> void:
	var m := world().real_estate
	var id := m.city_ids[_chart_city.selected]
	_chart.set_data(m.city(id)["price_hist"], m.hist_days)


func refresh() -> void:
	var w := world()
	var m := w.real_estate
	var p := player()
	_sub.text = "Häuserpreisindex %s · Bauzins 10 J. %s" % [Money.num(m.national_index(), 1), Money.pct(m.mortgage_rate(w, 10, 0.8, 85.0))]
	_update_offer()
	_update_mgmt()
	_update_tax()
	if not needs_rebuild():
		return
	_rebuilding = true
	for i in RealEstateMarket.BINDINGS.size():
		var b := RealEstateMarket.BINDINGS[i]
		_rates["%d Jahre fest" % b].text = Money.pct(m.mortgage_rate(w, b, 0.8, p.score))
	_rates["Staatsanleihe 10 J."].text = Money.pct(m.r10(w))
	_cities.clear()
	var root := _cities.create_item()
	for id in m.city_ids:
		var c := m.city(id)
		var ch := m.price_change_1y(id)
		UI.tree_row(_cities, root, [c["name"], c["desc"], Money.num(float(c["price"]), 0) + " €", UI.signed_pct(ch, 1),
				Money.num(float(c["market_rent"])) + " €", Money.num(float(c["mietspiegel"])) + " €",
				Money.pct(float(c["market_rent"]) * 12.0 / float(c["price"]) * 100.0), Money.pct(m.vacancy(id, "wohnung", w) * 100.0, 1),
				Money.pct(float(c["grest_pct"]), 1)], [null, UITheme.MUTED, null, UITheme.sign_color(ch)])
	_update_chart()

	_listings.clear()
	root = _listings.create_item()
	var ls := m.listings.duplicate()
	ls.sort_custom(func(a: Property, b: Property) -> bool: return a.ask < b.ask)
	for l: Property in ls:
		var y := m.gross_yield(l, l.ask)
		var it := UI.tree_row(_listings, root, [m.city_name(l.city), l.type_name(m.types) + ("" if l.units == 1 else " (%d Einh.)" % l.units),
				Money.num(l.size, 0) + " m²", str(l.year_built), "%d %%" % roundi(l.condition * 100.0), l.energy_name(),
				"%d/%d" % [l.occupied, l.units], Money.num(l.rent_m2) if l.occupied > 0 else "–", Money.fmt(l.ask),
				Money.num(Money.eur(l.ask) / l.size, 0), Money.pct(y, 1), Money.pct(l.makler_pct, 2) if l.makler_pct > 0.0 else "frei",
				UI.date_of(l.listed_until, true)],
				[null, null, null, null, null, UITheme.GREEN if l.energy <= 1 else (UITheme.RED if l.energy >= 6 else null)])
		it.set_metadata(0, l.id)
		if l.id == _sel_listing:
			it.select(0)
	_listings.custom_minimum_size.y = 40 + maxi(1, ls.size()) * 33
	if m.listing(_sel_listing) == null:
		_sel_listing = -1

	_own.clear()
	root = _own.create_item()
	var today := w.calendar.day_index
	for pr in p.re.properties:
		var lv := pr.loan
		var it2 := UI.tree_row(_own, root, [pr.title(m.types, m.cities), _usage(pr, today),
				Money.fmt(pr.rent_month()), Money.fmt(m.value_of(pr)),
				Money.fmt(int(lv["balance"])) if not lv.is_empty() else "schuldenfrei",
				Money.pct(float(lv["rate"])) if not lv.is_empty() else "–",
				UI.date_of(int(lv["bind_end"]), true) if not lv.is_empty() else "–",
				Money.fmt(pr.for_sale) if pr.for_sale > 0 else "–"],
				[null, UITheme.RED if not pr.arrears.is_empty() else null])
		it2.set_metadata(0, pr.id)
		if pr.id == _sel_prop:
			it2.select(0)
	_own_card.visible = not p.re.properties.is_empty()
	_own.custom_minimum_size.y = 40 + maxi(1, p.re.properties.size()) * 33
	if p.re.find(_sel_prop) == null:
		_sel_prop = -1
		_mgmt_card.visible = false
	_rebuilding = false


func _update_tax() -> void:
	var p := player()
	var vv := p.re.vv
	_tax["Mieteinnahmen"].text = Money.fmt(int(vv["rent"]))
	_tax["Schuldzinsen"].text = Money.fmt(-int(vv["interest"]))
	_tax["Bewirtschaftung, Instandhaltung"].text = Money.fmt(-int(vv["costs"]))
	_tax["Abschreibung (AfA)"].text = Money.fmt(-int(vv["afa"]))
	var r := p.re.vv_result(vv)
	UI.set_val(_tax["Ergebnis dieses Jahr"], UI.signed_money(r), UITheme.sign_color(float(r)))
	_tax["Ergebnis Vorjahr"].text = UI.signed_money(p.re.vv_result(p.re.vv_last)) if not p.re.vv_last.is_empty() else "–"
	_tax["Verlustvortrag"].text = Money.fmt(p.loss_carry)
	var a := p.last_assessment
	if a.is_empty():
		_tax["Letzter Steuerbescheid"].text = "–"
	else:
		var t := int(a["tax"])
		UI.set_val(_tax["Letzter Steuerbescheid"], "%d: %s %s" % [int(a["year"]), "Erstattung" if t < 0 else "Nachzahlung", Money.fmt(absi(t))],
				UITheme.GREEN if t < 0 else UITheme.TEXT)
