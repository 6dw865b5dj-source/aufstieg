class_name DepotScreen
extends BaseScreen
## Depot: Positionen aller Anlageklassen, Leerverkäufe, Kredit, offene Orders, Steuern und Umsätze.

const TX_NAMES := {"kauf": "Kauf", "verkauf": "Verkauf", "dividende": "Dividende", "kredit": "Kredit",
		"tilgung": "Sondertilgung", "ausbuchung": "Ausbuchung", "kupon": "Zinszahlung", "ausschuettung": "Ausschüttung",
		"rueckzahlung": "Rückzahlung", "faelligkeit": "Fälligkeit", "leerverkauf": "Leerverkauf", "eindeckung": "Eindeckung",
		"kompensation": "Dividendenausgleich", "bezugsrechte": "Bezugsrechte", "verlust": "Verlust", "immobilie": "Immobilie", "gewerbe": "Gewerbe"}

var _sub: Label
var _pos: Tree
var _shorts_card: PanelContainer
var _shorts: Tree
var _orders: Tree
var _tax: Dictionary
var _tx: Tree
var _summary: Dictionary
var _tax_card: PanelContainer


func build() -> void:
	_sub = title("Depot")
	var row := UI.hbox(12)
	add_child(row)
	var sc := UI.card("Depot gesamt")
	row.add_child(sc)
	_summary = UI.kv(UI.body(sc), ["Depotwert", "Einstand", "Unrealisiert", "Wertpapierkredit", "Freie Sicherheiten",
			"Broker", "Gebühren gesamt"], 1)
	var tc := UI.card("Steuern")
	_tax_card = tc
	row.add_child(tc)
	_tax = UI.kv(UI.body(tc), ["Freistellungsauftrag", "davon genutzt", "Aktienverlusttopf", "Allg. Verlusttopf",
			"Steuer dieses Jahr", "Kursgewinne dieses Jahr", "Dividenden/Zinsen dieses Jahr", "Private Veräußerungen (Krypto/Gold/Immobilien)"], 1)

	var pc := UI.card("Positionen")
	add_child(pc)
	_pos = UI.tree(["Ticker", "Name", "Art", "Stück", "Einstand/Stk.", "Kurs", "Wert", "Gewinn/Verlust", "in %"],
			[80, 0, 110, 80, 110, 90, 120, 130, 80])
	_pos.custom_minimum_size.y = 120
	_pos.item_selected.connect(func() -> void:
		var it := _pos.get_selected()
		if it != null:
			ui.open_instrument(str(it.get_metadata(0))))
	UI.body(pc).add_child(_pos)

	_shorts_card = UI.card("Leerverkäufe")
	add_child(_shorts_card)
	_shorts = UI.tree(["Ticker", "Name", "Stück", "Erlös (gesperrt)", "Kurs", "Rückkaufwert", "Gewinn/Verlust"], [80, 0, 80, 130, 90, 130, 130])
	_shorts.item_selected.connect(func() -> void:
		var it := _shorts.get_selected()
		if it != null:
			ui.open_instrument(str(it.get_metadata(0))))
	UI.body(_shorts_card).add_child(_shorts)

	var oc := UI.card("Offene Orders")
	add_child(oc)
	_orders = UI.tree(["Nr.", "Wertpapier", "Richtung", "Stück", "Typ", "Gültig bis"], [50, 0, 90, 70, 140, 170])
	_orders.custom_minimum_size.y = 80
	UI.body(oc).add_child(_orders)
	UI.body(oc).add_child(UI.button("Markierte Order löschen", func() -> void:
		var it := _orders.get_selected()
		if it != null:
			act("cancel_order", {"id": int(it.get_metadata(0))})))

	var xc := UI.card("Umsätze (neueste zuerst)")
	add_child(xc)
	_tx = UI.tree(["Datum", "Vorgang", "Wertpapier", "Stück", "Kurs", "Gebühr", "Steuer", "Betrag"], [100, 0, 90, 70, 90, 80, 90, 120])
	_tx.custom_minimum_size.y = 300
	UI.body(xc).add_child(_tx)


static func _pr(v: float) -> String:
	return Money.num(v, 4 if absf(v) < 1.0 and v != 0.0 else 2)


func refresh() -> void:
	if not needs_rebuild():
		return
	var w := world()
	var p := player()
	var value := p.depot_value(w)
	var basis := 0
	_pos.clear()
	var root := _pos.create_item()
	for t in p.positions.keys():
		var s := w.instrument(t)
		var n := p.shares_held(t)
		var cb := p.cost_basis(t)
		var v := p.position_value(w, t)
		basis += cb
		var gl := v - cb
		var it := UI.tree_row(_pos, root, [t, s.title() if s != null else t, s.kind_name() if s != null else "",
				Money.num(float(n), 0), _pr(Money.eur(cb) / n), _pr(s.price if s != null else 0.0), Money.fmt(v),
				UI.signed_money(gl), UI.signed_pct(float(gl) / float(maxi(cb, 1)) * 100.0, 1)],
				[UITheme.ACCENT, null, UITheme.MUTED, null, null, null, null, UITheme.sign_color(float(gl)), UITheme.sign_color(float(gl))])
		it.set_text_alignment(2, HORIZONTAL_ALIGNMENT_LEFT)
		it.set_metadata(0, t)
	_pos.custom_minimum_size.y = 40 + maxi(1, p.positions.size()) * 33

	_shorts_card.visible = not p.shorts.is_empty()
	_shorts.clear()
	var sroot := _shorts.create_item()
	for t in p.shorts.keys():
		var s2 := w.instrument(t)
		var sh: Dictionary = p.shorts[t]
		var cur := Money.c(int(sh["shares"]) * s2.price)
		var gl2 := int(sh["proceeds"]) - cur
		var it2 := UI.tree_row(_shorts, sroot, [t, s2.title(), str(sh["shares"]), Money.fmt(int(sh["proceeds"])), _pr(s2.price),
				Money.fmt(cur), UI.signed_money(gl2)], [UITheme.ACCENT, null, null, null, null, null, UITheme.sign_color(float(gl2))])
		it2.set_metadata(0, t)
	_shorts.custom_minimum_size.y = 40 + maxi(1, p.shorts.size()) * 33

	(UI.body(_tax_card).get_child(0) as Label).text = "STEUERN %d (ABGELTUNGSSTEUER 26,375 %%)" % w.calendar.year
	if p.positions.is_empty():
		_sub.text = "Noch keine Wertpapiere – such dir unter \"Börse\" etwas aus."
	else:
		_sub.text = "1 Position" if p.positions.size() == 1 else "%d Positionen" % p.positions.size()
	_summary["Depotwert"].text = Money.fmt(value)
	_summary["Einstand"].text = Money.fmt(basis)
	UI.set_val(_summary["Unrealisiert"], UI.signed_money(value - basis), UITheme.sign_color(float(value - basis)))
	if p.margin_enabled:
		UI.set_val(_summary["Wertpapierkredit"], Money.fmt(-p.margin_debt), UITheme.RED if p.margin_debt > 0 else UITheme.TEXT)
		var cap := p.margin_capacity(w)
		UI.set_val(_summary["Freie Sicherheiten"], Money.fmt(cap), UITheme.RED if cap < 0 else UITheme.TEXT)
	else:
		_summary["Wertpapierkredit"].text = "nicht freigeschaltet"
		_summary["Freie Sicherheiten"].text = "–"
	_summary["Broker"].text = str(p.broker()["name"])
	_summary["Gebühren gesamt"].text = Money.fmt(p.fees_total)

	_tax["Freistellungsauftrag"].text = Money.fmt(p.freistellung)
	_tax["davon genutzt"].text = Money.fmt(p.allowance_used)
	_tax["Aktienverlusttopf"].text = Money.fmt(p.pot_stocks)
	_tax["Allg. Verlusttopf"].text = Money.fmt(p.pot_other)
	_tax["Steuer dieses Jahr"].text = Money.fmt(p.tax_year)
	UI.set_val(_tax["Kursgewinne dieses Jahr"], UI.signed_money(p.realized_year), UITheme.sign_color(float(p.realized_year)))
	_tax["Dividenden/Zinsen dieses Jahr"].text = Money.fmt(p.dividends_year + p.interest_year)
	UI.set_val(_tax["Private Veräußerungen (Krypto/Gold/Immobilien)"], UI.signed_money(p.private_gains_year) + " (Abrechnung zum Jahresende)",
			UITheme.sign_color(float(p.private_gains_year)))

	_orders.clear()
	var oroot := _orders.create_item()
	for o in p.orders:
		var exp: int = o["expires"]
		var it3 := UI.tree_row(_orders, oroot, [str(o["id"]), str(o["ticker"]), Player._side_de(str(o["side"])),
				str(o["shares"]), Player._kind_de(o), "nächster Handelstag" if exp == -1 else UI.date_of(exp)])
		it3.set_metadata(0, int(o["id"]))
	_orders.custom_minimum_size.y = 40 + maxi(1, p.orders.size()) * 33

	_tx.clear()
	var troot := _tx.create_item()
	for i in range(p.transactions.size() - 1, maxi(-1, p.transactions.size() - 41), -1):
		var t: Dictionary = p.transactions[i]
		var amt: int = t["amount"]
		var label := str(TX_NAMES.get(t["kind"], t["kind"]))
		if str(t["note"]) != "":
			label += " (" + str(t["note"]) + ")"
		UI.tree_row(_tx, troot, [t["date"], label, t["ticker"], str(t["shares"]) if int(t["shares"]) > 0 else "",
				_pr(float(t["price"])) if float(t["price"]) > 0.0 else "", Money.fmt(int(t["fee"])) if int(t["fee"]) > 0 else "",
				Money.fmt(int(t["tax"])) if int(t["tax"]) > 0 else "", UI.signed_money(amt)],
				[null, null, UITheme.ACCENT, null, null, null, null, UITheme.sign_color(float(amt))])
