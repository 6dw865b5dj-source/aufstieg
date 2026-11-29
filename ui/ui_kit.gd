class_name UI
extends RefCounted
## Kleine Bausteine, um Oberflächen im Code aufzubauen.


static func label(text: String = "", size: int = 0, color: Color = Color.TRANSPARENT) -> Label:
	var l := Label.new()
	l.text = text
	if size > 0:
		l.add_theme_font_size_override("font_size", size)
	if color.a > 0.0:
		l.add_theme_color_override("font_color", color)
	return l


static func muted(text: String = "", size: int = 0) -> Label:
	return label(text, size, UITheme.MUTED)


static func value_label(align_right: bool = true) -> Label:
	var l := Label.new()
	if align_right:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l


static func button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


static func hbox(sep: int = -1) -> HBoxContainer:
	var b := HBoxContainer.new()
	if sep >= 0:
		b.add_theme_constant_override("separation", sep)
	return b


static func vbox(sep: int = -1) -> VBoxContainer:
	var b := VBoxContainer.new()
	if sep >= 0:
		b.add_theme_constant_override("separation", sep)
	return b


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


## Karte mit Überschrift. Inhalt per card.get_meta("body") (VBoxContainer).
static func card(title: String, expand: bool = true) -> PanelContainer:
	var p := PanelContainer.new()
	if expand:
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := vbox(6)
	p.add_child(v)
	if title != "":
		v.add_child(label(title.to_upper(), 12, UITheme.MUTED))
	p.set_meta("body", v)
	return p


static func body(card_node: PanelContainer) -> VBoxContainer:
	return card_node.get_meta("body")


## Zweispaltiges Raster aus Bezeichnung und Wert. Gibt die Wert-Labels als Dictionary zurück.
static func kv(parent: Control, keys: Array, cols: int = 2) -> Dictionary:
	var g := GridContainer.new()
	g.columns = cols * 2
	parent.add_child(g)
	var out := {}
	for k in keys:
		var kl := muted(str(k))
		g.add_child(kl)
		var vl := value_label()
		vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(vl)
		out[k] = vl
	return out


static func set_val(l: Label, text: String, color: Color = UITheme.TEXT) -> void:
	l.text = text
	l.add_theme_color_override("font_color", color)


static func tree(titles: Array, min_widths: Array = [], left_cols: int = 2) -> Tree:
	var t := Tree.new()
	t.set_meta("left", left_cols)
	t.columns = titles.size()
	t.column_titles_visible = true
	t.hide_root = true
	t.select_mode = Tree.SELECT_ROW
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in titles.size():
		t.set_column_title(i, str(titles[i]))
		t.set_column_title_alignment(i, HORIZONTAL_ALIGNMENT_LEFT if i < left_cols else HORIZONTAL_ALIGNMENT_RIGHT)
		if i < min_widths.size():
			t.set_column_custom_minimum_width(i, int(min_widths[i]))
		t.set_column_expand(i, i == 1 or (i < min_widths.size() and int(min_widths[i]) == 0))
	return t


static func tree_row(t: Tree, root: TreeItem, cells: Array, colors: Array = []) -> TreeItem:
	var it := t.create_item(root)
	var left: int = t.get_meta("left", 2)
	for i in cells.size():
		it.set_text(i, str(cells[i]))
		if i >= left:
			it.set_text_alignment(i, HORIZONTAL_ALIGNMENT_RIGHT)
		if i < colors.size() and colors[i] is Color:
			it.set_custom_color(i, colors[i])
	return it


static func spin(min_v: float, max_v: float, step: float, value: float, suffix: String = "") -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = value
	s.suffix = suffix
	s.custom_minimum_size.x = 130
	s.get_line_edit().add_theme_stylebox_override("normal", UITheme.box(UITheme.PANEL_DARK, UITheme.BORDER, 4, 6))
	return s


static func option(items: Array) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	return o


static func date_of(day_index: int, short: bool = false) -> String:
	var d: Dictionary = Time.get_date_dict_from_unix_time(day_index * 86400)
	if short:
		return "%02d.%02d.%02d" % [d["day"], d["month"], int(d["year"]) % 100]
	return "%02d.%02d.%04d" % [d["day"], d["month"], d["year"]]


static func signed_pct(v: float, decimals: int = 2) -> String:
	return ("+" if v > 0.0 else "") + Money.pct(v, decimals)


static func signed_money(cents: int) -> String:
	return ("+" if cents > 0 else "") + Money.fmt(cents)
