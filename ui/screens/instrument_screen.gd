class_name InstrumentScreen
extends BaseScreen
## Detailseite für ETFs, Anleihen, Rohstoff-ETCs, Kryptowährungen und Optionsscheine.

var ticker := ""
var _title: Label
var _sub: Label
var _price: Label
var _chg: Label
var _chart: ChartCard
var _order: OrderPanel
var _info_box: VBoxContainer
var _info_rows := -1


func set_ticker(t: String) -> void:
	ticker = t
	_info_rows = -1
	if _order != null:
		_order.set_ticker(t)
		_chart.set_instrument(world().instrument(t))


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
	var ic := UI.card("Eckdaten")
	add_child(ic)
	_info_box = UI.body(ic)
	if ticker != "":
		set_ticker(ticker)


func refresh() -> void:
	var s := world().instrument(ticker)
	if s == null:
		return
	_title.text = s.title()
	_sub.text = "%s · %s%s" % [s.ticker, s.kind_name(), "" if s.listed else " · nicht mehr handelbar"]
	var dec := 4 if s.price < 1.0 else 2
	if s.kind == "anleihe":
		var b: BondInstrument = s
		_price.text = Money.num(b.clean_price(world().calendar.day_index), 2) + " %"
	else:
		_price.text = Money.num(s.price, dec) + " €"
	var chg := s.day_change_pct()
	UI.set_val(_chg, UI.signed_pct(chg), UITheme.sign_color(chg))
	_order.update_holding()
	if not needs_rebuild():
		return
	_chart.set_instrument(s)
	_order.update_preview()
	var rows := s.info(world())
	if rows.size() != _info_rows:
		for c in _info_box.get_children():
			if c is GridContainer:
				c.queue_free()
		var keys: Array = []
		for r in rows:
			keys.append(r[0])
		_info_box.set_meta("kv", UI.kv(_info_box, keys, 2))
		_info_rows = rows.size()
	var kv: Dictionary = _info_box.get_meta("kv")
	for r in rows:
		if kv.has(r[0]):
			kv[r[0]].text = str(r[1])
