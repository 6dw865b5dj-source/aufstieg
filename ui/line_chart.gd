class_name LineChart
extends Control
## Liniendiagramm mit Füllung, Gitter, Achsenbeschriftung und Fadenkreuz beim Überfahren.

var values := PackedFloat64Array()
var days := PackedInt32Array()  ## optional: Tagesindex je Wert für die Datumsachse
var auto_color := true
var line_color := UITheme.ACCENT
var decimals := 2
var suffix := ""
var _hover := -1


func _init() -> void:
	custom_minimum_size = Vector2(320, 230)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_data(v: PackedFloat64Array, d: PackedInt32Array = PackedInt32Array()) -> void:
	values = v
	days = d
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var n := values.size()
		if n < 2:
			return
		var plot := _plot_rect()
		var t := clampf((event.position.x - plot.position.x) / plot.size.x, 0.0, 1.0)
		_hover = roundi(t * (n - 1))
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hover = -1
		queue_redraw()
	elif what == NOTIFICATION_RESIZED:
		queue_redraw()


func _plot_rect() -> Rect2:
	return Rect2(8, 10, maxf(size.x - 88, 10), maxf(size.y - 34, 10))


func _fmt(v: float) -> String:
	return Money.num(v, decimals) + suffix


func _draw() -> void:
	var font := get_theme_default_font()
	var fs := 12
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.PANEL_DARK)
	var n := values.size()
	if n < 2:
		draw_string(font, Vector2(12, size.y / 2), "Noch keine Daten", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UITheme.MUTED)
		return
	var plot := _plot_rect()
	var lo := values[0]
	var hi := values[0]
	for v in values:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	if hi - lo < 1e-9:
		hi += 1.0
		lo -= 1.0
	var pad := (hi - lo) * 0.06
	lo -= pad
	hi += pad
	var col := line_color
	if auto_color:
		col = UITheme.GREEN if values[n - 1] >= values[0] else UITheme.RED

	# Gitter und Werte rechts
	for i in 5:
		var fy := float(i) / 4.0
		var y := plot.position.y + plot.size.y * fy
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), Color("1d242e"), 1.0)
		var val := hi - (hi - lo) * fy
		draw_string(font, Vector2(plot.end.x + 6, y + 4), _fmt(val), HORIZONTAL_ALIGNMENT_LEFT, 80, fs, UITheme.MUTED)

	# Punkte (auf Pixelbreite ausgedünnt)
	var step := maxi(1, n / maxi(int(plot.size.x), 1))
	var pts := PackedVector2Array()
	var i := 0
	while i < n:
		pts.append(_pt(plot, i, n, values[i], lo, hi))
		i += step
	if (n - 1) % step != 0:
		pts.append(_pt(plot, n - 1, n, values[n - 1], lo, hi))
	var poly := pts.duplicate()
	poly.append(Vector2(pts[pts.size() - 1].x, plot.end.y))
	poly.append(Vector2(pts[0].x, plot.end.y))
	var fill := col
	fill.a = 0.10
	draw_colored_polygon(poly, fill)
	draw_polyline(pts, col, 1.6, true)

	# Datumsachse
	if days.size() == n:
		for k in [0, n / 2, n - 1]:
			var x := plot.position.x + plot.size.x * float(k) / float(n - 1)
			var txt := UI.date_of(days[k], true)
			var al := HORIZONTAL_ALIGNMENT_LEFT
			var xo := x
			if k == n - 1:
				xo = x - 60
			elif k != 0:
				xo = x - 30
			draw_string(font, Vector2(xo, size.y - 6), txt, al, 70, fs, UITheme.MUTED)

	# Fadenkreuz
	if _hover >= 0 and _hover < n:
		var hp := _pt(plot, _hover, n, values[_hover], lo, hi)
		draw_line(Vector2(hp.x, plot.position.y), Vector2(hp.x, plot.end.y), Color(1, 1, 1, 0.25), 1.0)
		draw_circle(hp, 3.5, col)
		var txt := _fmt(values[_hover])
		if days.size() == n:
			txt = UI.date_of(days[_hover]) + "   " + txt
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 14
		var bx := clampf(hp.x + 8, 0, size.x - w)
		draw_rect(Rect2(bx, plot.position.y, w, 22), UITheme.PANEL)
		draw_rect(Rect2(bx, plot.position.y, w, 22), UITheme.BORDER, false, 1.0)
		draw_string(font, Vector2(bx + 7, plot.position.y + 16), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UITheme.TEXT)


func _pt(plot: Rect2, i: int, n: int, v: float, lo: float, hi: float) -> Vector2:
	return Vector2(plot.position.x + plot.size.x * float(i) / float(n - 1),
			plot.end.y - plot.size.y * (v - lo) / (hi - lo))
