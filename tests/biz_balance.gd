extends SceneTree
## Balancing-Lauf Kleingewerbe: jede Geschäftsidee in jeder Stadt, Inhaber in Vollzeit
## (bzw. nebenberuflich mit --employed), Personal laut Businessplan (Abgänge werden
## nachbesetzt), Standardpreis und -marketing, 5 Jahre. Gewinn vor Steuern und Unternehmerlohn.
## Aufruf: godot --headless --path . -s res://tests/biz_balance.gd [-- --employed]


func _init() -> void:
	var employed := OS.get_cmdline_user_args().has("--employed")
	var seeds := [1, 2, 3, 4]
	var cfg: Dictionary = GameWorld._load("res://data/businesses.json")
	print("Inhaber %s, %d Welten je Kombination, Gewinn/Jahr vor Steuern (Prognose Jahr 1 / Jahr 3 in Klammern)" % [
			"nebenberuflich" if employed else "in Vollzeit", seeds.size()])
	for type in cfg["types"].keys():
		var line := "%-26s" % str(cfg["types"][type]["name"])
		for city in cfg["cities"].keys():
			var y1 := 0.0
			var y35 := 0.0
			var worst := 1e12
			var fc1 := 0.0
			var fc3 := 0.0
			for sd in seeds:
				var w := GameWorld.new()
				w.setup(sd)
				w.add_player("Bal")
				var p := w.player
				p.giro = Money.c(200000.0)
				p.employed = employed
				var e := p.biz
				var f := e.forecast(w, p, str(type), str(city))
				fc1 += Money.eur(int(f["y1"]["profit"]))
				fc3 += Money.eur(int(f["y3"]["profit"]))
				var r := w.act("biz_found", {"type": type, "city": city, "loan": 0.0, "staff": true})
				if not r["ok"]:
					print("Gründung fehlgeschlagen: ", r["msg"])
					continue
				for m in 60:
					w.run_days(1)
					while w.calendar.day != 1:
						w.step_day()
				var h := e.hist_profit
				var s1 := 0.0
				var s35 := 0.0
				for i in h.size():
					if i < 12:
						s1 += h[i]
					elif i >= 24:
						s35 += h[i]
				y1 += s1
				y35 += s35 / 3.0
				worst = minf(worst, s35 / 3.0)
				w.dispose()
			var n := float(seeds.size())
			line += " | %s %6.0f / %6.0f (%5.0f/%5.0f) min %6.0f" % [str(city).left(4), y1 / n, y35 / n, fc1 / n, fc3 / n, worst]
		print(line)
	quit(0)
