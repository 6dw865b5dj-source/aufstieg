class_name BankScreen
extends BaseScreen
## Bank & Job: Konten, Kredite, Bonität, Freistellungsauftrag, Broker, Arbeitsplatz.

const TERMS := [12, 24, 36, 48, 60, 72, 84]

var _giro: Dictionary
var _tg: Dictionary
var _tg_amount: SpinBox
var _loans: Tree
var _repay_amount: SpinBox
var _loan_amount: SpinBox
var _loan_term: OptionButton
var _offer: Label
var _score_bar: ProgressBar
var _score_text: Label
var _fsa: SpinBox
var _fsa_label: Label
var _broker_opt: OptionButton
var _broker_info: Label
var _broker_ids: Array[String] = []
var _job: Dictionary
var _quit_btn: Button
var _result: Label
var _margin: Dictionary
var _margin_btn: Button
var _margin_amount: SpinBox
var _wallet_label: Label
var _wallet_btn: Button


func build() -> void:
	title("Bank & Job")
	_result = UI.label("", 14)
	add_child(_result)

	var r1 := UI.hbox(12)
	add_child(r1)
	var gc := UI.card("Girokonto")
	r1.add_child(gc)
	_giro = UI.kv(UI.body(gc), ["Saldo", "Dispo-Rahmen", "Dispo-Zins"], 1)
	var tc := UI.card("Tagesgeld")
	r1.add_child(tc)
	_tg = UI.kv(UI.body(tc), ["Guthaben", "Zins p. a."], 1)
	var th := UI.hbox(6)
	UI.body(tc).add_child(th)
	_tg_amount = UI.spin(50, 10000000, 50, 100, " €")
	th.add_child(_tg_amount)
	th.add_child(UI.button("Einzahlen", func() -> void: act("tagesgeld", {"amount": _tg_amount.value}, _result)))
	th.add_child(UI.button("Auszahlen", func() -> void: act("tagesgeld", {"amount": -_tg_amount.value}, _result)))
	var sc := UI.card("Bonität")
	r1.add_child(sc)
	_score_bar = ProgressBar.new()
	_score_bar.max_value = 100
	_score_bar.show_percentage = false
	_score_bar.custom_minimum_size.y = 14
	UI.body(sc).add_child(_score_bar)
	_score_text = UI.muted("")
	_score_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.body(sc).add_child(_score_text)

	var lc := UI.card("Deine Kredite")
	add_child(lc)
	_loans = UI.tree(["Nr.", "Bezeichnung", "Restschuld", "Zins", "Rate", "Restlaufzeit", "Status"], [50, 0, 120, 80, 100, 110, 110])
	_loans.custom_minimum_size.y = 80
	UI.body(lc).add_child(_loans)
	var rh := UI.hbox(6)
	UI.body(lc).add_child(rh)
	rh.add_child(UI.muted("Sondertilgung für markierten Kredit:"))
	_repay_amount = UI.spin(50, 1000000, 50, 100, " €")
	rh.add_child(_repay_amount)
	rh.add_child(UI.button("Sondertilgung", func() -> void:
		var it := _loans.get_selected()
		if it == null:
			UI.set_val(_result, "Bitte zuerst einen Kredit in der Tabelle markieren.", UITheme.YELLOW)
			return
		act("repay", {"id": int(it.get_metadata(0)), "amount": _repay_amount.value}, _result)))
	rh.add_child(UI.muted("(Vorfälligkeitsentschädigung 1 %, bei ≤ 12 Monaten Restlaufzeit 0,5 %)", 12))

	var r2 := UI.hbox(12)
	add_child(r2)
	var nc := UI.card("Neuer Ratenkredit")
	r2.add_child(nc)
	var ng := UI.hbox(6)
	UI.body(nc).add_child(ng)
	ng.add_child(UI.muted("Betrag"))
	_loan_amount = UI.spin(500, 75000, 100, 2000, " €")
	ng.add_child(_loan_amount)
	ng.add_child(UI.muted("Laufzeit"))
	_loan_term = UI.option(TERMS.map(func(m: int) -> String: return "%d Monate" % m))
	_loan_term.selected = 2
	ng.add_child(_loan_term)
	_offer = UI.label("", 14)
	_offer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.body(nc).add_child(_offer)
	UI.body(nc).add_child(UI.button("Kredit beantragen", func() -> void:
		act("loan", {"amount": _loan_amount.value, "months": TERMS[_loan_term.selected]}, _result)))
	_loan_amount.value_changed.connect(func(_v: float) -> void: _update_offer())
	_loan_term.item_selected.connect(func(_i: int) -> void: _update_offer())

	var fc := UI.card("Freistellungsauftrag")
	r2.add_child(fc)
	_fsa_label = UI.muted("")
	_fsa_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.body(fc).add_child(_fsa_label)
	var fh := UI.hbox(6)
	UI.body(fc).add_child(fh)
	_fsa = UI.spin(0, 1000, 50, 1000, " €")
	fh.add_child(_fsa)
	fh.add_child(UI.button("Erteilen", func() -> void: act("freistellung", {"amount": _fsa.value}, _result)))

	var bc := UI.card("Broker")
	r2.add_child(bc)
	_broker_opt = OptionButton.new()
	for id in player().brokers.keys():
		_broker_ids.append(str(id))
		_broker_opt.add_item(str(player().brokers[id]["name"]))
	_broker_opt.item_selected.connect(func(_i: int) -> void: _update_broker_info())
	UI.body(bc).add_child(_broker_opt)
	_broker_info = UI.muted("")
	_broker_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.body(bc).add_child(_broker_info)
	UI.body(bc).add_child(UI.button("Depot übertragen", func() -> void:
		act("broker", {"id": _broker_ids[_broker_opt.selected]}, _result)))

	var r3 := UI.hbox(12)
	add_child(r3)
	var mc := UI.card("Wertpapierkredit (Lombardkredit)")
	r3.add_child(mc)
	var mi := UI.muted("Beleihe dein Depot: Aktien je nach Größe 40–60 %, ETFs 70 %, Staatsanleihen 80 %, Gold 50 %, Krypto und Optionsscheine 0 %. Fallen die Kurse, droht eine Nachschussforderung. Ab 5.000 € Depotwert und Bonität 70; Leerverkäufe ab 25.000 € Nettovermögen.", 12)
	mi.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.body(mc).add_child(mi)
	_margin = UI.kv(UI.body(mc), ["Status", "Kredit genutzt", "Zins p. a.", "Beleihungswert Depot", "Freie Sicherheiten"], 1)
	var mh := UI.hbox(6)
	UI.body(mc).add_child(mh)
	_margin_btn = UI.button("Freischalten", func() -> void:
		act("margin", {"on": not player().margin_enabled}, _result))
	mh.add_child(_margin_btn)
	_margin_amount = UI.spin(50, 10000000, 50, 500, " €")
	mh.add_child(_margin_amount)
	mh.add_child(UI.button("Tilgen", func() -> void: act("margin_repay", {"amount": _margin_amount.value}, _result)))

	var kc := UI.card("Krypto-Verwahrung")
	r3.add_child(kc)
	_wallet_label = UI.muted("")
	_wallet_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.body(kc).add_child(_wallet_label)
	_wallet_btn = UI.button("", func() -> void: act("crypto_wallet", {"on": not player().crypto_wallet}, _result))
	UI.body(kc).add_child(_wallet_btn)

	var jc := UI.card("Arbeit")
	add_child(jc)
	_job = UI.kv(UI.body(jc), ["Status", "Brutto / Monat", "Sozialabgaben", "Lohnsteuer + Soli", "Netto / Monat", "Fixkosten / Monat"], 3)
	_quit_btn = UI.button("Job kündigen …", _confirm_quit)
	UI.body(jc).add_child(_quit_btn)


func _confirm_quit() -> void:
	var d := ConfirmationDialog.new()
	d.title = "Job kündigen?"
	d.dialog_text = "Wenn du selbst kündigst, bekommst du kein Arbeitslosengeld (Sperrzeit).\nDu lebst dann von deinem Vermögen. Wirklich kündigen?"
	d.ok_button_text = "Kündigen"
	d.cancel_button_text = "Abbrechen"
	add_child(d)
	d.confirmed.connect(func() -> void:
		act("quit_job", {}, _result)
		d.queue_free())
	d.canceled.connect(d.queue_free)
	d.popup_centered()


func _update_offer() -> void:
	var p := player()
	var o := p.loan_offer(world(), Money.c(_loan_amount.value), TERMS[_loan_term.selected])
	var txt := str(o.get("msg", ""))
	if o.has("total"):
		txt += "\nGesamtrückzahlung: %s (Zinskosten %s)" % [Money.fmt(int(o["total"])), Money.fmt(int(o["total"]) - int(o["amount"]))]
	UI.set_val(_offer, txt, UITheme.TEXT if o.get("ok", false) else UITheme.YELLOW)


func _update_broker_info() -> void:
	var b: Dictionary = player().brokers[_broker_ids[_broker_opt.selected]]
	var cur := _broker_ids[_broker_opt.selected] == player().broker_id
	_broker_info.text = str(b["info"]) + ("\n(aktueller Broker)" if cur else "")


func refresh() -> void:
	var w := world()
	var p := player()
	UI.set_val(_giro["Saldo"], Money.fmt(p.giro), UITheme.RED if p.giro < 0 else UITheme.TEXT)
	_giro["Dispo-Rahmen"].text = Money.fmt(p.dispo_limit(w))
	_giro["Dispo-Zins"].text = Money.pct(p.dispo_rate(w))
	_tg["Guthaben"].text = Money.fmt(p.tagesgeld)
	_tg["Zins p. a."].text = Money.pct(p.tagesgeld_rate(w))
	_score_bar.value = p.score
	var sc := p.score
	var verdict := "sehr gut" if sc >= 90 else ("gut" if sc >= 75 else ("ausreichend" if sc >= 60 else "schlecht – keine neuen Kredite"))
	_score_text.text = "%d von 100 (%s). Pünktliche Raten verbessern sie langsam, geplatzte Raten und Dispo am Limit verschlechtern sie stark." % [roundi(sc), verdict]
	_fsa_label.text = "Aktuell: %s, davon %s genutzt. Bis zu 1.000 € Kapitalerträge im Jahr bleiben steuerfrei." % [
			Money.fmt(p.freistellung), Money.fmt(p.allowance_used)]
	if p.margin_enabled:
		_margin["Status"].text = "freigeschaltet"
		UI.set_val(_margin["Kredit genutzt"], Money.fmt(p.margin_debt), UITheme.RED if p.margin_debt > 0 else UITheme.TEXT)
		var cap := p.margin_capacity(w)
		UI.set_val(_margin["Freie Sicherheiten"], Money.fmt(cap), UITheme.RED if cap < 0 else UITheme.GREEN)
		_margin_btn.text = "Kündigen"
	else:
		_margin["Status"].text = "nicht freigeschaltet"
		_margin["Kredit genutzt"].text = "–"
		_margin["Freie Sicherheiten"].text = "–"
		_margin_btn.text = "Freischalten"
	_margin["Zins p. a."].text = Money.pct(p.margin_rate(w))
	_margin["Beleihungswert Depot"].text = Money.fmt(p.collateral_value(w))
	_wallet_label.text = ("Deine Coins liegen in deiner eigenen Wallet: sicher vor Hackerangriffen auf die Börse, aber jeder Verkauf kostet 2 € Netzwerkgebühr."
			if p.crypto_wallet else "Deine Coins liegen auf der Kryptobörse: bequem und günstig, aber bei einem Hackerangriff droht der Totalverlust. Übertragen kostet 2 € je Coin-Art.")
	_wallet_btn.text = "Zurück auf die Börse übertragen" if p.crypto_wallet else "In eigene Wallet übertragen"
	if not needs_rebuild():
		return
	_update_offer()
	_update_broker_info()
	_loans.clear()
	var root := _loans.create_item()
	for l in p.loans:
		var it := UI.tree_row(_loans, root, [str(l["id"]), str(l["label"]), Money.fmt(int(l["balance"]) + int(l["arrears"])),
				Money.pct(float(l["rate"])), Money.fmt(int(l["payment"])), "%d Monate" % int(l["months_left"]), str(l["status"])],
				[null, null, null, null, null, null, UITheme.RED if str(l["status"]) != "laufend" or int(l["arrears"]) > 0 else UITheme.GREEN])
		it.set_metadata(0, int(l["id"]))
	_loans.custom_minimum_size.y = 40 + maxi(1, p.loans.size()) * 33
	var s := p.salary(w)
	if p.employed:
		_job["Status"].text = p.job_title
		_job["Brutto / Monat"].text = Money.fmt(Money.c(float(s["gross"])))
		_job["Sozialabgaben"].text = Money.fmt(-Money.c(float(s["social"])))
		_job["Lohnsteuer + Soli"].text = Money.fmt(-Money.c(float(s["tax"])))
	else:
		_job["Status"].text = "Arbeitslosengeld (%d Monate)" % p.alg_months_left if p.alg_months_left > 0 else "ohne Job"
		for k in ["Brutto / Monat", "Sozialabgaben", "Lohnsteuer + Soli"]:
			_job[k].text = "–"
	_job["Netto / Monat"].text = Money.fmt(p.net_income_month(w))
	_job["Fixkosten / Monat"].text = Money.fmt(-p.fixed_costs(w))
	_quit_btn.disabled = not p.employed
