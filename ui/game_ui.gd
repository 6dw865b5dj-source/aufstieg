class_name GameUI
extends Control
## Hauptoberfläche: Hauptmenü, Zeitsteuerung, Navigation und Bildschirme.

const SPEEDS: Array[float] = [0.0, 0.25, 0.5, 1.0, 5.0, 20.0]  ## Spieltage pro Sekunde
const SPEED_NAMES: Array[String] = ["Pause", "¼×", "½×", "1×", "5×", "20×"]
const REFRESH_INTERVAL := 0.12

var world: GameWorld
var speed := 0
var _last_speed := 2
var _acc := 0.0
var _refresh_acc := 0.0
var _pause_requested := false
var _last_year := 0

var _root: Control
var _content: ScrollContainer
var _screens: Dictionary = {}
var _current := ""
var _nav_buttons: Dictionary = {}
var _speed_buttons: Array[Button] = []
var _top: Dictionary = {}
var _status: Label
var _status_time := 0.0
var _overlay: Control


const SETTINGS := "user://settings.cfg"
const UI_SCALES: Array[float] = [1.0, 1.15, 1.3]


func _ready() -> void:
	theme = UITheme.make()
	_apply_ui_scale(_load_ui_scale())
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := Panel.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--shot="):
			_screenshot_mode(a.get_slice("=", 1))
			return
	show_main_menu()


# ================================================================ Hauptmenü

func _clear_root() -> void:
	if _root != null:
		_root.queue_free()
	_root = null
	for k in _screens.keys():
		var sc: Node = _screens[k]
		if sc.get_parent() == null:
			sc.free()
	_screens.clear()
	_nav_buttons.clear()
	_speed_buttons.clear()
	_current = ""


func show_main_menu() -> void:
	speed = 0
	if world != null:
		world.dispose()
		world = null
	_clear_root()
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_root = center
	var box := UI.vbox(14)
	box.custom_minimum_size.x = 520
	center.add_child(box)
	var title := UI.label("AUFSTIEG", 54, UITheme.TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := UI.muted("Vom Kredit zum Konzern", 18)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)

	var c := UI.card("Neues Spiel")
	box.add_child(c)
	var b := UI.body(c)
	b.add_child(UI.muted("Du bist 22, hast einen Job und einen Konsumkredit über 1.000 €. Der Rest liegt bei dir."))
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "Dein Name"
	name_edit.text = "Alex"
	b.add_child(name_edit)
	var seed_edit := LineEdit.new()
	seed_edit.placeholder_text = "Welt-Seed (leer = zufällig)"
	b.add_child(seed_edit)
	var test_cb := CheckBox.new()
	test_cb.text = "Testmodus: 200.000 € Startkapital, 5.500 € brutto (zum Ausprobieren der Immobilien)"
	b.add_child(test_cb)
	b.add_child(UI.button("Spiel starten", func() -> void:
		var sd := int(seed_edit.text) if seed_edit.text.is_valid_int() else randi() % 1000000
		var nm := name_edit.text.strip_edges()
		start_new_game(nm if nm != "" else "Alex", sd, test_cb.button_pressed)))

	var saves := SaveGame.list_saves()
	var lc := UI.card("Spiel laden")
	box.add_child(lc)
	var lb := UI.body(lc)
	if saves.is_empty():
		lb.add_child(UI.muted("Noch keine Spielstände."))
	for s in saves:
		var row := UI.hbox()
		lb.add_child(row)
		var info := UI.label("%s – %s   (%s)%s" % [s.get("player", "?"), s.get("date", "?"), Money.fmt_big(float(s.get("net_worth", 0.0))),
				"  [Test]" if s.get("test_start", false) else ""])
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		var slot := str(s["slot"])
		row.add_child(UI.button("Laden", load_game.bind(slot)))
	if not OS.has_feature("web"):
		box.add_child(UI.button("Beenden", func() -> void: get_tree().quit()))
	else:
		var hint := UI.muted("Browserversion: Spielstände werden in diesem Browser gespeichert. Tipp: In Safari über „Teilen“ und „Zum Home-Bildschirm“ als App im Vollbild starten.", 13)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(hint)


func start_new_game(p_name: String, seed_value: int, p_test_start: bool = false) -> void:
	world = GameWorld.new()
	world.setup(seed_value)
	world.add_player(p_name, "res://data", p_test_start)
	_enter_game()


func load_game(slot: String) -> void:
	_clear_root()
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(c)
	_root = c
	c.add_child(UI.label("Spielstand wird berechnet …", 22))
	await get_tree().process_frame
	await get_tree().process_frame
	var w := SaveGame.load_slot(slot)
	if w == null:
		show_main_menu()
		_toast("Spielstand ungültig oder aus einer älteren Version.", UITheme.RED)
		return
	world = w
	_enter_game()


func _slot() -> String:
	return world.player.name.validate_filename() + ("_test" if world.test_start else "")


func save_game() -> void:
	if world == null:
		return
	var slot := _slot()
	var r := SaveGame.save(world, slot)
	_toast(str(r["msg"]), UITheme.GREEN if r["ok"] else UITheme.RED)


# ================================================================ Spielansicht

func _enter_game() -> void:
	_clear_root()
	world.news_posted.connect(_on_news)
	_last_year = world.calendar.year
	var main := UI.vbox(0)
	main.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(main)
	_root = main
	main.add_child(_build_top_bar())
	var mid := UI.hbox(0)
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(mid)
	mid.add_child(_build_nav())
	var content_panel := PanelContainer.new()
	var cp := UITheme.box(UITheme.BG, UITheme.BG, 0, 16, 0)
	cp.content_margin_right = 6
	content_panel.add_theme_stylebox_override("panel", cp)
	content_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(content_panel)
	_content = ScrollContainer.new()
	_content.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content_panel.add_child(_content)
	var sb := PanelContainer.new()
	sb.add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, UITheme.BORDER, 0, 10, 1))
	main.add_child(sb)
	_status = UI.muted("")
	sb.add_child(_status)

	_screens = {
		"overview": OverviewScreen.new(), "market": MarketScreen.new(), "company": CompanyScreen.new(),
		"instrument": InstrumentScreen.new(),
		"depot": DepotScreen.new(), "realestate": RealEstateScreen.new(), "business": BusinessScreen.new(), "bank": BankScreen.new(), "news": NewsScreen.new(),
	}
	for k in _screens.keys():
		var s: BaseScreen = _screens[k]
		s.ui = self
		s.build()
	show_screen("overview")
	set_speed(0)
	_refresh_all()


func _exit_tree() -> void:
	_clear_root()
	if world != null:
		world.dispose()


func _build_top_bar() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, UITheme.BORDER, 0, 14, 1))
	var h := UI.hbox(14)
	p.add_child(h)
	h.add_child(UI.label("AUFSTIEG", 18, UITheme.ACCENT))
	_top["date"] = UI.label("", 16)
	_top["date"].custom_minimum_size.x = 150
	h.add_child(_top["date"])
	var sp := UI.hbox(4)
	h.add_child(sp)
	for i in SPEEDS.size():
		var b := UI.button(SPEED_NAMES[i], set_speed.bind(i))
		b.toggle_mode = true
		b.custom_minimum_size.x = 52
		if SPEEDS[i] > 0.0:
			b.tooltip_text = "%s Tage pro Sekunde – ein Spieljahr dauert etwa %s" % [Money.num(SPEEDS[i], 2), _year_duration(SPEEDS[i])]
		sp.add_child(b)
		_speed_buttons.append(b)
	h.add_child(UI.spacer())
	for k in ["Nettovermögen", "Girokonto", StockExchange.INDEX_NAME, "Leitzins", "Konjunktur"]:
		var v := UI.vbox(0)
		v.add_child(UI.muted(k, 11))
		var l := UI.label("", 15)
		v.add_child(l)
		_top[k] = l
		h.add_child(v)
	var menu := MenuButton.new()
	menu.text = "Menü"
	menu.flat = false
	var pm := menu.get_popup()
	pm.add_item("Speichern", 0)
	pm.add_item("Hauptmenü", 1)
	if not OS.has_feature("web"):
		pm.add_item("Beenden", 2)
	pm.add_separator("Anzeigegröße")
	for i in UI_SCALES.size():
		pm.add_item("%d %%" % roundi(UI_SCALES[i] * 100.0), 10 + i)
	pm.id_pressed.connect(_on_menu)
	h.add_child(menu)
	return p


## Anzeigegröße (für Tablets): Standard 115 % auf Touch-Geräten, sonst 100 %
func _load_ui_scale() -> float:
	var cf := ConfigFile.new()
	var default := 1.15 if DisplayServer.is_touchscreen_available() else 1.0
	if cf.load(SETTINGS) != OK:
		return default
	return float(cf.get_value("ui", "scale", default))


func _apply_ui_scale(s: float) -> void:
	get_tree().root.content_scale_factor = s


func set_ui_scale(s: float) -> void:
	_apply_ui_scale(s)
	var cf := ConfigFile.new()
	cf.load(SETTINGS)
	cf.set_value("ui", "scale", s)
	cf.save(SETTINGS)
	_toast("Anzeigegröße %d %%" % roundi(s * 100.0), UITheme.GREEN)


func _on_menu(id: int) -> void:
	if id >= 10 and id < 10 + UI_SCALES.size():
		set_ui_scale(UI_SCALES[id - 10])
		return
	match id:
		0:
			save_game()
		1:
			save_game()
			show_main_menu()
		2:
			save_game()
			get_tree().quit()


func _build_nav() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, UITheme.BORDER, 0, 10, 1))
	p.custom_minimum_size.x = 180
	var v := UI.vbox(4)
	p.add_child(v)
	for e in [["overview", "Übersicht"], ["market", "Börse"], ["depot", "Depot"], ["realestate", "Immobilien"], ["business", "Gewerbe"], ["bank", "Bank & Job"], ["news", "Nachrichten"]]:
		var b := UI.button(str(e[1]), show_screen.bind(str(e[0])))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		v.add_child(b)
		_nav_buttons[e[0]] = b
	v.add_child(UI.spacer())
	v.add_child(UI.muted("Leertaste: Pause/Weiter\n1–6: Tempo", 11))
	return p


## Wechselt den Bildschirm am Ende des Frames. So kann ein Steuerelement (Tabellenzeile,
## Knopf), das den Wechsel auslöst, seine Eingabe erst fertig verarbeiten, bevor es
## aus dem Szenenbaum entfernt wird.
func show_screen(id: String) -> void:
	_show_screen.call_deferred(id)


func _show_screen(id: String) -> void:
	if not _screens.has(id):
		return
	if _current != "" and _screens.has(_current):
		_content.remove_child(_screens[_current])
	_current = id
	_content.add_child(_screens[id])
	_content.scroll_vertical = 0
	for k in _nav_buttons.keys():
		_nav_buttons[k].button_pressed = (k == id or ((id == "company" or id == "instrument") and k == "market"))
	_screens[id].force = true
	_screens[id].refresh()


## Öffnet die passende Detailseite: Firmenprofil für Aktien, sonst die Wertpapierseite.
func open_instrument(ticker: String) -> void:
	var inst := world.instrument(ticker)
	if inst == null:
		return
	if inst.kind == "aktie":
		open_company(ticker)
	else:
		_screens["instrument"].set_ticker(ticker)
		show_screen("instrument")


func open_company(ticker: String) -> void:
	_screens["company"].set_ticker(ticker)
	show_screen("company")


static func _year_duration(days_per_sec: float) -> String:
	var sec := 365.0 / days_per_sec
	if sec >= 120.0:
		return "%d Minuten" % roundi(sec / 60.0)
	return "%d Sekunden" % roundi(sec)


func set_speed(i: int) -> void:
	if world != null and world.player.insolvent:
		i = 0
	speed = i
	if i > 0:
		_last_speed = i
	for k in _speed_buttons.size():
		_speed_buttons[k].button_pressed = (k == i)


func _unhandled_key_input(event: InputEvent) -> void:
	if world == null or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: int = event.keycode
	if k == KEY_SPACE:
		set_speed(0 if speed > 0 else _last_speed)
	elif k >= KEY_1 and k <= KEY_6:
		set_speed(k - KEY_1)


func _process(delta: float) -> void:
	if _status != null and _status_time > 0.0:
		_status_time -= delta
		if _status_time <= 0.0:
			_status.add_theme_color_override("font_color", UITheme.MUTED)
	if world == null or _current == "":
		return
	if speed > 0:
		_acc += delta * SPEEDS[speed]
		var n := mini(int(_acc), 40)
		_acc -= int(_acc)
		_pause_requested = false
		for i in n:
			world.step_day()
			if world.calendar.year != _last_year:
				_last_year = world.calendar.year
				SaveGame.save(world, _slot() + "_auto")
			if _pause_requested:
				set_speed(0)
				_acc = 0.0
				break
	_refresh_acc += delta
	if _refresh_acc >= REFRESH_INTERVAL:
		_refresh_acc = 0.0
		_refresh_all()


func _refresh_all() -> void:
	if world == null:
		return
	var w := world
	var p := w.player
	var wd: Array[String] = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
	_top["date"].text = "%s, %s" % [wd[w.calendar.weekday], w.calendar.date_de()]
	var nw := p.net_worth(w)
	UI.set_val(_top["Nettovermögen"], Money.fmt(nw), UITheme.sign_color(float(nw)))
	UI.set_val(_top["Girokonto"], Money.fmt(p.giro), UITheme.RED if p.giro < 0 else UITheme.TEXT)
	var ih := w.exchange.index_hist
	var chg := 0.0
	if ih.size() >= 2:
		chg = (ih[ih.size() - 1] / ih[ih.size() - 2] - 1.0) * 100.0
	UI.set_val(_top[StockExchange.INDEX_NAME], "%s  %s" % [Money.num(w.exchange.index_level, 0), UI.signed_pct(chg)], UITheme.sign_color(chg))
	_top["Leitzins"].text = Money.pct(w.macro.policy_rate)
	var rc := UITheme.TEXT
	if w.macro.regime == Macro.Regime.REZESSION:
		rc = UITheme.RED
	elif w.macro.regime == Macro.Regime.BOOM:
		rc = UITheme.GREEN
	UI.set_val(_top["Konjunktur"], w.macro.regime_name(), rc)
	if _screens.has(_current):
		_screens[_current].refresh()


func _on_news(item: Dictionary) -> void:
	if str(item["kind"]) == "spieler" or item.get("pause", false):
		_toast("%s  %s" % [item["date"], item["text"]], UITheme.ACCENT)
	if item.get("pause", false) and speed > 0:
		_pause_requested = true
	if item.get("game_over", false):
		_pause_requested = true
		call_deferred("_show_game_over")


func _toast(text: String, color: Color = UITheme.ACCENT) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", color)
	_status_time = 6.0


func _show_game_over() -> void:
	set_speed(0)
	_overlay = CenterContainer.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)
	var c := UI.card("Spielende")
	c.custom_minimum_size.x = 460
	_overlay.add_child(c)
	var b := UI.body(c)
	b.add_child(UI.label("Privatinsolvenz", 30, UITheme.RED))
	b.add_child(UI.muted("Deine Schulden übersteigen dauerhaft dein Vermögen. Für die nächsten Jahre bist du raus."))
	b.add_child(UI.label("Erreicht am %s im Alter von %d Jahren." % [world.calendar.date_de(), world.player.age(world)]))
	b.add_child(UI.button("Zum Hauptmenü", func() -> void:
		_overlay.queue_free()
		show_main_menu()))


# ================================================================ Screenshots (Test)

func _screenshot_mode(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	start_new_game("Test", 7)
	world.act("freistellung", {"amount": 1000.0})
	world.run_days(3)
	while not world.calendar.is_trading_day():
		world.step_day()
	var s: Stock = world.exchange.listed_stocks()[2]
	world.act("order", {"ticker": s.ticker, "side": "buy", "shares": maxi(1, int(600.0 / s.price)), "kind": "market"})
	world.run_days(420)
	for id in ["overview", "market", "depot", "bank", "news"]:
		show_screen(id)
		_refresh_all()
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, id])
	# Echter Mausklick auf die erste Zeile der Börsenliste
	show_screen("market")
	await get_tree().process_frame
	await get_tree().process_frame
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = Vector2(400, 252)
		ev.global_position = ev.position
		Input.parse_input_event(ev)
		await get_tree().process_frame
	await get_tree().process_frame
	print("Nach Klick auf Börsenzeile: Bildschirm = " + _current)
	# Echtzeit-Ablauf prüfen: 2 Sekunden mit 40 Tagen/s
	show_screen("overview")
	var d0 := world.calendar.day_index
	set_speed(5)
	await get_tree().create_timer(2.0).timeout
	set_speed(0)
	print("Echtzeit: %d Tage in 2 s simuliert" % (world.calendar.day_index - d0))
	# Order über die Maske aufgeben
	open_company(s.ticker)
	var cs: CompanyScreen = _screens["company"]
	print("Order über Maske: " + cs._order.submit_for_test(2))
	_refresh_all()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/company.png" % dir)
	# Alle Anlageklassen der Börse
	show_screen("market")
	await get_tree().process_frame
	var ms: MarketScreen = _screens["market"]
	for k in ["etf", "anleihe", "rohstoff", "krypto", "optionsschein"]:
		ms._set_kind(k)
		await get_tree().process_frame
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s/market_%s.png" % [dir, k])
	# Detailseiten mit Order über die Maske
	for t in ["LMA", world.markets.bonds[2].ticker, "GOLD"]:
		open_instrument(t)
		await get_tree().process_frame
		var isc: InstrumentScreen = _screens["instrument"]
		print("Order %s über Maske: %s" % [t, isc._order.submit_for_test(2)])
		_refresh_all()
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s/instrument_%s.png" % [dir, t])
	show_screen("depot")
	await get_tree().process_frame
	_refresh_all()
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/depot2.png" % dir)
	# Immobilien: Angebot auswählen (Finanzierungsrechner), dann mit Testkapital kaufen
	var res: RealEstateScreen = _screens["realestate"]
	show_screen("realestate")
	await get_tree().process_frame
	var l0: Property = world.real_estate.listings[0]
	res._select_listing(l0.id)
	_refresh_all()
	await get_tree().process_frame
	await get_tree().process_frame
	_content.scroll_vertical = 1250
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/realestate_offer.png" % dir)
	world.player.giro += Money.c(250000.0)
	world.player.gross_base = 5500.0
	var cheap: Property = null
	for l in world.real_estate.listings:
		if l.type == "wohnung" and l.occupied > 0 and (cheap == null or l.ask < cheap.ask):
			cheap = l
	if cheap != null:
		res._select_listing(cheap.id)
		print("Immobilienkauf über Maske: " + str(world.act("re_buy", {"id": cheap.id, "price": res._price.value,
				"equity": res._equity.value, "bind": 10, "tilgung": 2.0})["msg"]))
	world.run_days(70)
	if not world.player.re.properties.is_empty():
		res._sel_prop = world.player.re.properties[0].id
	show_screen("realestate")
	await get_tree().process_frame
	_refresh_all()
	await get_tree().process_frame
	await get_tree().process_frame
	res._update_mgmt(true)
	_content.scroll_vertical = 1400
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/realestate_own.png" % dir)
	# Gewerbe: Businessplan ansehen, Foodtruck gründen, ein Jahr laufen lassen
	var bs: BusinessScreen = _screens["business"]
	show_screen("business")
	await get_tree().process_frame
	_refresh_all()
	await get_tree().process_frame
	await get_tree().process_frame
	_content.scroll_vertical = 0
	get_viewport().get_texture().get_image().save_png("%s/business_plan.png" % dir)
	world.player.employed = false
	print("Gründung über Aktion: " + str(world.act("biz_found", {"type": "foodtruck", "city": "bergau", "loan": 20000.0, "staff": true})["msg"]))
	world.act("biz_auto_draw", {"amount": 1800.0})
	world.run_days(400)
	bs._sel = world.player.biz.businesses[0].id
	show_screen("business")
	await get_tree().process_frame
	_refresh_all()
	await get_tree().process_frame
	bs._update_detail(true)
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/business_run.png" % dir)
	_content.scroll_vertical = 700
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/business_detail.png" % dir)
	show_screen("overview")
	await get_tree().process_frame
	_refresh_all()
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/overview2.png" % dir)
	world.dispose()
	world = null
	show_main_menu()
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/menu.png" % dir)
	get_tree().quit()
