class_name OverviewScreen
extends BaseScreen
## Übersicht: Vermögen, letzter Monat, Wirtschaft, Index- und Vermögensverlauf, Meldungen.

var _sub: Label
var _assets: Dictionary
var _month: Dictionary
var _macro: Dictionary
var _nw_big: Label
var _index_chart: LineChart
var _nw_chart: LineChart
var _news: RichTextLabel
var _hint: Label


func build() -> void:
	_sub = title("Übersicht")
	var row := UI.hbox(12)
	add_child(row)

	var a := UI.card("Vermögen")
	row.add_child(a)
	_nw_big = UI.label("", 30)
	UI.body(a).add_child(_nw_big)
	_assets = UI.kv(UI.body(a), ["Girokonto", "Tagesgeld", "Depotwert", "Leerverkäufe", "Immobilien", "Gewerbe", "Kredite", "Bonität"], 1)

	var m := UI.card("Letzter Monat")
	row.add_child(m)
	_month = UI.kv(UI.body(m), ["Einkommen (netto)", "Fixkosten", "Kreditraten", "Zinsen", "Mieteinnahmen", "Immobilienkosten", "Baufinanzierung", "Entnahmen Gewerbe", "Krankenvers. / ESt-Vorausz.", "Sonstiges", "Überschuss"], 1)

	var e := UI.card("Wirtschaft in %s" % world().country.name)
	row.add_child(e)
	_macro = UI.kv(UI.body(e), ["Konjunktur", "Outputlücke", "Inflation", "Leitzins", "Arbeitslosigkeit", "Tagesgeldzins"], 1)

	_hint = UI.label("", 14, UITheme.YELLOW)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_hint)

	var charts := UI.hbox(12)
	add_child(charts)
	var ic := UI.card("Leitindex %s (gesamte Historie)" % StockExchange.INDEX_NAME)
	charts.add_child(ic)
	_index_chart = LineChart.new()
	_index_chart.decimals = 0
	UI.body(ic).add_child(_index_chart)
	var nc := UI.card("Dein Nettovermögen (monatlich)")
	charts.add_child(nc)
	_nw_chart = LineChart.new()
	_nw_chart.decimals = 0
	_nw_chart.suffix = " €"
	UI.body(nc).add_child(_nw_chart)

	var nwc := UI.card("Aktuelle Meldungen")
	add_child(nwc)
	_news = RichTextLabel.new()
	_news.bbcode_enabled = true
	_news.fit_content = true
	_news.scroll_active = false
	UI.body(nwc).add_child(_news)


func refresh() -> void:
	var w := world()
	var p := player()
	_sub.text = "%s, %d Jahre · %s" % [p.name, p.age(w), p.job_title if p.employed else "ohne Job"]
	var nw := p.net_worth(w)
	UI.set_val(_nw_big, Money.fmt(nw), UITheme.sign_color(float(nw)))
	UI.set_val(_assets["Girokonto"], Money.fmt(p.giro), UITheme.RED if p.giro < 0 else UITheme.TEXT)
	_assets["Tagesgeld"].text = Money.fmt(p.tagesgeld)
	_assets["Depotwert"].text = Money.fmt(p.depot_value(w))
	_assets["Gewerbe"].text = Money.fmt(p.biz.equity()) if p.biz.registered else "–"
	var rv := p.re.value(w)
	_assets["Immobilien"].text = Money.fmt(rv) if rv > 0 else "–"
	var debts := p.loan_balance() + p.margin_debt + p.re.debt()
	UI.set_val(_assets["Kredite"], Money.fmt(-debts), UITheme.RED if debts > 0 else UITheme.TEXT)
	var sv := p.short_collateral() - p.short_value(w)
	UI.set_val(_assets["Leerverkäufe"], UI.signed_money(sv) if not p.shorts.is_empty() else "–", UITheme.sign_color(float(sv)))
	_assets["Bonität"].text = "%d / 100" % roundi(p.score)

	var lm := p.last_month
	if not lm.is_empty():
		var inc: int = lm["income"]
		var fc: int = lm["fixed"]
		var lo: int = lm["loans"]
		var it: int = lm["interest"]
		var ev: int = lm["events"]
		var rent: int = lm.get("rent", 0)
		var rc: int = lm.get("re_costs", 0)
		var mo: int = lm.get("mortgage", 0)
		var dr: int = lm.get("draw", 0)
		var so: int = int(lm.get("social", 0)) + int(lm.get("est", 0))
		UI.set_val(_month["Entnahmen Gewerbe"], UI.signed_money(dr) if dr != 0 else "–", UITheme.sign_color(float(dr)))
		UI.set_val(_month["Krankenvers. / ESt-Vorausz."], Money.fmt(-so) if so > 0 else "–", UITheme.RED if so > 0 else UITheme.TEXT)
		UI.set_val(_month["Mieteinnahmen"], Money.fmt(rent) if rent > 0 else "–", UITheme.GREEN if rent > 0 else UITheme.TEXT)
		UI.set_val(_month["Immobilienkosten"], Money.fmt(-rc) if rc > 0 else "–", UITheme.RED if rc > 0 else UITheme.TEXT)
		UI.set_val(_month["Baufinanzierung"], Money.fmt(-mo) if mo > 0 else "–", UITheme.RED if mo > 0 else UITheme.TEXT)
		UI.set_val(_month["Einkommen (netto)"], Money.fmt(inc), UITheme.GREEN)
		UI.set_val(_month["Fixkosten"], Money.fmt(-fc), UITheme.RED)
		UI.set_val(_month["Kreditraten"], Money.fmt(-lo), UITheme.RED if lo > 0 else UITheme.TEXT)
		UI.set_val(_month["Zinsen"], UI.signed_money(it), UITheme.sign_color(float(it)))
		UI.set_val(_month["Sonstiges"], UI.signed_money(ev), UITheme.sign_color(float(ev)))
		var net := inc - fc - lo + it + ev + rent - rc - mo + dr - so
		UI.set_val(_month["Überschuss"], UI.signed_money(net), UITheme.sign_color(float(net)))
	else:
		for k in _month.keys():
			_month[k].text = "–"

	var mc := w.macro
	_macro["Konjunktur"].text = mc.regime_name()
	UI.set_val(_macro["Outputlücke"], UI.signed_pct(mc.output_gap, 1), UITheme.sign_color(mc.output_gap))
	_macro["Inflation"].text = Money.pct(mc.inflation, 1)
	_macro["Leitzins"].text = Money.pct(mc.policy_rate)
	_macro["Arbeitslosigkeit"].text = Money.pct(mc.unemployment, 1)
	_macro["Tagesgeldzins"].text = Money.pct(p.tagesgeld_rate(w))

	var hints: Array[String] = []
	if p.freistellung == 0:
		hints.append("Du hast noch keinen Freistellungsauftrag erteilt – Zinsen, Dividenden und Kursgewinne werden ab dem ersten Euro versteuert (Bank & Job).")
	if p.giro < 0:
		hints.append("Dein Girokonto ist im Dispo (%s Zinsen p. a.)." % Money.pct(p.dispo_rate(w)))
	_hint.text = "\n".join(hints)
	_hint.visible = not hints.is_empty()

	_index_chart.set_data(w.exchange.index_hist, w.exchange.day_hist)
	_nw_chart.set_data(p.networth_hist)

	var txt := ""
	var shown := 0
	for i in range(w.news.size() - 1, -1, -1):
		var it2: Dictionary = w.news[i]
		if str(it2["kind"]) == "zins" and shown > 3:
			continue
		var col := "#8792a2"
		if str(it2["kind"]) == "spieler":
			col = "#4ea1ff"
		elif str(it2["kind"]) == "insolvenz":
			col = "#f85149"
		txt += "[color=#5a6472]%s[/color]  [color=%s]%s[/color]\n" % [it2["date"], col, it2["text"]]
		shown += 1
		if shown >= 10:
			break
	_news.text = txt
