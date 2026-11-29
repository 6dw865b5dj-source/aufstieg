class_name UITheme
extends RefCounted
## Dunkles, datenorientiertes Erscheinungsbild (Finanzsoftware-Optik).

const BG := Color("0d1117")
const PANEL := Color("161b22")
const PANEL_DARK := Color("10151c")
const PANEL_HOVER := Color("1f2630")
const BORDER := Color("2a3340")
const TEXT := Color("d6dde6")
const MUTED := Color("8792a2")
const ACCENT := Color("4ea1ff")
const ACCENT_DARK := Color("1f4f80")
const GREEN := Color("3fb950")
const RED := Color("f85149")
const YELLOW := Color("d29922")

const FONT_SIZE := 15


static func sign_color(v: float) -> Color:
	if v > 1e-9:
		return GREEN
	if v < -1e-9:
		return RED
	return TEXT


static func box(bg: Color, border: Color = BORDER, radius: int = 6, pad: int = 10, border_w: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.6
	sb.content_margin_bottom = pad * 0.6
	return sb


static func make() -> Theme:
	var t := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Segoe UI", "Arial", "Noto Sans", "DejaVu Sans"])
	font.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	t.default_font = font
	t.default_font_size = FONT_SIZE

	for type in ["Label", "Button", "LineEdit", "OptionButton", "CheckBox", "Tree", "RichTextLabel", "PopupMenu", "SpinBox", "MenuButton", "ItemList"]:
		t.set_color("font_color", type, TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)

	t.set_stylebox("panel", "PanelContainer", box(PANEL))
	t.set_stylebox("panel", "Panel", box(BG, BG, 0, 0, 0))
	t.set_stylebox("panel", "PopupMenu", box(PANEL, BORDER, 4, 6))
	t.set_stylebox("panel", "PopupPanel", box(PANEL, BORDER, 4, 8))
	t.set_stylebox("panel", "AcceptDialog", box(PANEL, BORDER, 6, 12))
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_stylebox("hover", "PopupMenu", box(ACCENT_DARK, ACCENT_DARK, 3, 4))

	var btn_n := box(Color("1c2430"), BORDER, 5, 12)
	var btn_h := box(PANEL_HOVER, ACCENT_DARK, 5, 12)
	var btn_p := box(ACCENT_DARK, ACCENT, 5, 12)
	var btn_d := box(Color("151a21"), Color("20262f"), 5, 12)
	for type in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", type, btn_n)
		t.set_stylebox("hover", type, btn_h)
		t.set_stylebox("pressed", type, btn_p)
		t.set_stylebox("hover_pressed", type, btn_p)
		t.set_stylebox("disabled", type, btn_d)
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, Color("5a6472"))

	var le := box(PANEL_DARK, BORDER, 4, 8)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", box(PANEL_DARK, ACCENT, 4, 8))
	t.set_stylebox("read_only", "LineEdit", le)
	t.set_color("caret_color", "LineEdit", ACCENT)

	t.set_stylebox("panel", "Tree", box(PANEL_DARK, BORDER, 4, 4))
	t.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	t.set_stylebox("selected", "Tree", box(ACCENT_DARK, ACCENT_DARK, 0, 2))
	t.set_stylebox("selected_focus", "Tree", box(ACCENT_DARK, ACCENT_DARK, 0, 2))
	t.set_stylebox("hovered", "Tree", box(PANEL_HOVER, PANEL_HOVER, 0, 2))
	t.set_stylebox("title_button_normal", "Tree", box(PANEL, BORDER, 0, 6))
	t.set_stylebox("title_button_hover", "Tree", box(PANEL_HOVER, BORDER, 0, 6))
	t.set_stylebox("title_button_pressed", "Tree", box(ACCENT_DARK, BORDER, 0, 6))
	t.set_color("title_button_color", "Tree", MUTED)
	t.set_color("font_selected_color", "Tree", Color.WHITE)
	t.set_color("guide_color", "Tree", Color("1d242e"))
	t.set_constant("v_separation", "Tree", 6)
	t.set_constant("draw_guides", "Tree", 1)
	t.set_constant("draw_relationship_lines", "Tree", 0)

	t.set_stylebox("normal", "RichTextLabel", StyleBoxEmpty.new())
	t.set_stylebox("background", "ProgressBar", box(PANEL_DARK, BORDER, 4, 0))
	t.set_stylebox("fill", "ProgressBar", box(ACCENT, ACCENT, 4, 0))
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_constant("separation", "HBoxContainer", 8)
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("h_separation", "GridContainer", 18)
	t.set_constant("v_separation", "GridContainer", 5)
	return t
