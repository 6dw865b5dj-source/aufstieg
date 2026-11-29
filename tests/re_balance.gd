extends SceneTree
## Balancing-Lauf Immobilien: Musterinvestition (Wohnung, 20 % + Nebenkosten Eigenkapital,
## 10 Jahre Zinsbindung, 2 % Tilgung) je Stadt, 10 Jahre halten, dann steuerfrei verkaufen.
## Vergleich: Eigenkapital-Rendite p. a. (IRR) gegen den Aktienindex (Total Return).
## Aufruf: godot --headless --path . -s res://tests/re_balance.gd


func _init() -> void:
	var res := {}
	var idx: Array[float] = []
	for sd in [1, 2, 3, 4, 5, 6, 7, 8]:
		for ci in 4:
			var w := GameWorld.new()
			w.setup(sd)
			w.add_player("Bal")
			var p := w.player
			p.gross_base = 5000.0
			p.score = 88.0
			p.giro = Money.c(150000.0)
			var m := w.real_estate
			var l: Property = m.listings[0]
			l.type = "wohnung"
			l.units = 1
			l.city = m.city_ids[ci]
			l.size = 65.0
			l.year_built = 1985
			l.condition = 0.6
			l.energy = 4
			l.occupied = 1
			l.arrears.clear()
			l.rent_m2 = snappedf(m.mietspiegel_m2(l), 0.01)
			l.ask = m.value_of(l)
			l.reserve = l.ask
			var nk := m.purchase_costs(l, l.ask)
			var eq := int(nk["total"]) + roundi(l.ask * 0.2)
			var g0 := p.giro
			var r := w.act("re_buy", {"id": l.id, "price": Money.eur(l.ask), "equity": Money.eur(eq), "bind": 10, "tilgung": 2.0})
			if not r["ok"]:
				print("Kauf fehlgeschlagen: ", r["msg"])
				continue
			var invested := g0 - p.giro
			var tr0 := w.exchange.tr_level
			# Monatliche Zahlungsströme der Immobilie aus Sicht des Eigenkapitals
			var flows: Array[float] = [-Money.eur(invested)]
			for mo in 120:
				var before := p.re.properties[0] if not p.re.properties.is_empty() else null
				w.run_days(1)
				while w.calendar.day != 1:
					w.step_day()
				var lm := p.last_month
				flows.append(Money.eur(int(lm["rent"]) - int(lm["re_costs"]) - int(lm["mortgage"])))
				if before == null:
					break
			# Steuer: Effekt der V+V-Verluste/Gewinne ist im Giro, hier vereinfacht nicht enthalten
			var pr := p.re.properties[0]
			var val := m.value_of(pr)
			var out := val - int(pr.loan.get("balance", 0)) - roundi(val * 0.02)
			flows[flows.size() - 1] += Money.eur(out)
			var irr := _irr(flows) * 100.0
			if sd == 1:
				var sr := 0.0
				for i in range(1, flows.size()):
					sr += flows[i]
				print("%s: Preis %s, EK %s, Darlehen %s @ %s, Rate %s | nach 10 J: Wert %s, Rest %s, Miete/Monat %s (%.2f €/m²), Kosten %s, Summe lfd. CF %s, Zustand %.2f, IRR %.1f" % [
						m.city_name(l.city), Money.fmt(l.purchase_price), Money.fmt(invested), Money.fmt(int(pr.loan["principal"])),
						Money.pct(float(pr.loan["rate"])), Money.fmt(int(pr.loan["payment"])), Money.fmt(val), Money.fmt(int(pr.loan["balance"])),
						Money.fmt(pr.rent_month()), pr.rent_m2, Money.fmt(p.re.running_costs(w, pr)), Money.num(sr - Money.eur(out), 0), pr.condition, irr])
			var k: String = m.city_name(l.city)
			if not res.has(k):
				res[k] = [] as Array[float]
			var arr: Array[float] = res[k]
			arr.append(irr)
			if ci == 0:
				idx.append((pow(w.exchange.tr_level / tr0, 0.1) - 1.0) * 100.0)
			w.dispose()
	for k in res.keys():
		var a: Array[float] = res[k]
		print("%s: Eigenkapitalrendite (vor Steuern) Ø %.1f %% p. a. (min %.1f, max %.1f)" % [k, _mean(a), a.min(), a.max()])
	print("Aktienindex Total Return im selben Zeitraum: Ø %.1f %% p. a." % _mean(idx))
	quit(0)


static func _mean(a: Array[float]) -> float:
	var s := 0.0
	for v in a:
		s += v
	return s / maxf(1.0, a.size())


## Interner Zinsfuß monatlicher Zahlungen, annualisiert (Bisektion)
static func _irr(f: Array[float]) -> float:
	var lo := -0.05
	var hi := 0.05
	for it in 100:
		var mid := (lo + hi) / 2.0
		var npv := 0.0
		for i in f.size():
			npv += f[i] / pow(1.0 + mid, i)
		if npv > 0.0:
			lo = mid
		else:
			hi = mid
	return pow(1.0 + (lo + hi) / 2.0, 12.0) - 1.0
