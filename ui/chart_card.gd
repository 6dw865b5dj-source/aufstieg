class_name ChartCard
extends PanelContainer
## Kursverlauf eines Wertpapiers mit Zeitraumwahl (1M, 6M, 1J, 5J, Max).

const RANGES := [["1M", 1.0 / 12.0], ["6M", 0.5], ["1J", 1.0], ["5J", 5.0], ["Max", 0.0]]

var inst: Instrument
var _years := 1.0
var _chart: LineChart
var _btns: Array[Button] = []


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_stretch_ratio = 2.0
	var v := UI.vbox(6)
	add_child(v)
	v.add_child(UI.label("KURSVERLAUF", 12, UITheme.MUTED))
	var rb := UI.hbox(4)
	v.add_child(rb)
	for r in RANGES:
		var b := UI.button(str(r[0]), set_range.bind(float(r[1])))
		b.toggle_mode = true
		rb.add_child(b)
		_btns.append(b)
	_chart = LineChart.new()
	_chart.custom_minimum_size.y = 300
	v.add_child(_chart)
	set_range(1.0)


func set_instrument(i: Instrument) -> void:
	inst = i
	_chart.decimals = 4 if i != null and i.price < 1.0 else 2
	update()


func set_range(years: float) -> void:
	_years = years
	for k in RANGES.size():
		_btns[k].button_pressed = is_equal_approx(float(RANGES[k][1]), years)
	update()


func update() -> void:
	if inst == null:
		return
	var per_year := 365 if inst.trades_daily else 252
	var n := 0 if _years <= 0.0 else roundi(_years * per_year)
	var v := BaseScreen.tail32(inst.closes, n)
	var d := BaseScreen.tail_days(inst.close_days, n)
	_chart.set_data(v, d if d.size() == v.size() else PackedInt32Array())
