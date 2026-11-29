class_name NewsScreen
extends BaseScreen
## Nachrichtenticker mit Filter.

const FILTERS := [["Alle", ""], ["Persönlich", "spieler"], ["Unternehmen", "firma"], ["Insolvenzen & Börsengänge", "insolvenz|ipo"],
		["Zinsen", "zins"], ["Konjunktur & Markt", "konjunktur|markt|anlage"], ["Immobilien", "immobilien"]]

var _filter: OptionButton
var _text: RichTextLabel
var _count := -1


func build() -> void:
	title("Nachrichten")
	_filter = UI.option(FILTERS.map(func(f: Array) -> String: return str(f[0])))
	_filter.item_selected.connect(func(_i: int) -> void:
		_count = -1
		refresh())
	add_child(_filter)
	var c := UI.card("")
	add_child(c)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	UI.body(c).add_child(_text)


func refresh() -> void:
	var w := world()
	if w.news.size() == _count and not force:
		return
	force = false
	_count = w.news.size()
	var kinds := str(FILTERS[_filter.selected][1]).split("|", false)
	var colors := {"spieler": "#4ea1ff", "insolvenz": "#f85149", "ipo": "#3fb950", "firma": "#d29922",
			"zins": "#8792a2", "immobilien": "#a371f7", "anlage": "#c9d1d9", "konjunktur": "#c9d1d9", "markt": "#f85149"}
	var txt := ""
	var shown := 0
	for i in range(w.news.size() - 1, -1, -1):
		var it: Dictionary = w.news[i]
		var k := str(it["kind"])
		if not kinds.is_empty() and not kinds.has(k):
			continue
		txt += "[color=#5a6472]%s[/color]   [color=%s]%s[/color]\n" % [it["date"], colors.get(k, "#d6dde6"), it["text"]]
		shown += 1
		if shown >= 200:
			break
	_text.text = txt if txt != "" else "[color=#8792a2]Keine Meldungen.[/color]"
