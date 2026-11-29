class_name BaseScreen
extends VBoxContainer
## Grundlage aller Bildschirme: Zugriff auf Welt und Spieler, Aufbau und Aktualisierung.

var ui: GameUI
var force := true  ## erzwingt Neuaufbau von Tabellen beim nächsten refresh()
var _last_day := -1


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)


func world() -> GameWorld:
	return ui.world


func player() -> Player:
	return ui.world.player


func build() -> void:
	pass


## true, wenn seit dem letzten Aufruf ein Tag vergangen ist oder force gesetzt war.
func needs_rebuild() -> bool:
	var d := world().calendar.day_index
	if force or d != _last_day:
		force = false
		_last_day = d
		return true
	return false


func refresh() -> void:
	pass


func title(text: String, sub: String = "") -> Label:
	var h := UI.hbox(12)
	add_child(h)
	var t := UI.label(text, 26)
	h.add_child(t)
	var s := UI.muted(sub, 15)
	s.size_flags_vertical = Control.SIZE_SHRINK_END
	h.add_child(s)
	return s


## Führt eine Spieleraktion aus und meldet das Ergebnis.
func act(type: String, p: Dictionary, result_label: Label = null) -> Dictionary:
	var r := world().act(type, p)
	var col := UITheme.GREEN if r.get("ok", false) else UITheme.RED
	if result_label != null:
		UI.set_val(result_label, str(r.get("msg", "")), col)
	ui._toast(str(r.get("msg", "")), col)
	force = true
	ui._refresh_all()
	return r


static func tail64(src: PackedFloat64Array, n: int) -> PackedFloat64Array:
	if n <= 0 or n >= src.size():
		return src
	return src.slice(src.size() - n)


static func tail32(src: PackedFloat32Array, n: int) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var start := 0 if (n <= 0 or n >= src.size()) else src.size() - n
	out.resize(src.size() - start)
	for i in out.size():
		out[i] = src[start + i]
	return out


static func tail_days(src: PackedInt32Array, n: int) -> PackedInt32Array:
	if n <= 0 or n >= src.size():
		return src
	return src.slice(src.size() - n)
