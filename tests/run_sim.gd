extends SceneTree
## Headless-Lauf der Kernsimulation mit Statistik für das Balancing.
##
## Aufruf:
##   godot --headless --path <projekt> -s res://tests/run_sim.gd -- --years=20 --seed=42 --seeds=1
## Optionen: --years=N  --seed=S  --seeds=K (mehrere Welten)  --quiet (keine Jahrestabelle)

var _failures: Array[String] = []


func _init() -> void:
	var years := 20
	var seed0 := 42
	var seeds := 1
	var quiet := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--years="):
			years = int(a.get_slice("=", 1))
		elif a.begins_with("--seed="):
			seed0 = int(a.get_slice("=", 1))
		elif a.begins_with("--seeds="):
			seeds = int(a.get_slice("=", 1))
		elif a == "--quiet":
			quiet = true

	var t0 := Time.get_ticks_msec()
	_check_determinism(seed0)
	_check_calendar()

	var all: Array[Dictionary] = []
	for i in seeds:
		all.append(_run(seed0 + i, years, quiet or seeds > 1))
	if seeds > 1:
		_print_aggregate(all)

	print("")
	if _failures.is_empty():
		print("ALLE PRÜFUNGEN BESTANDEN (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	else:
		for f in _failures:
			print("FEHLER: " + f)
	quit(0 if _failures.is_empty() else 1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _check_determinism(seed_value: int) -> void:
	var a := GameWorld.new()
	a.setup(seed_value)
	a.run_year()
	a.run_year()
	var b := GameWorld.new()
	b.setup(seed_value)
	b.run_year()
	b.run_year()
	_check(a.exchange.tr_level == b.exchange.tr_level and a.macro.cpi == b.macro.cpi,
			"Determinismus verletzt: gleicher Seed ergibt unterschiedliche Welten")
	a.dispose()
	b.dispose()


func _check_calendar() -> void:
	var e := SimCalendar.easter_sunday(2027)
	_check(e == Vector2i(3, 28), "Ostern 2027 falsch berechnet: %s" % e)
	var cal := SimCalendar.new()
	cal.setup(2027, ["01-01"], [-2, 1])
	_check(not cal.is_trading_day(), "01.01.2027 darf kein Handelstag sein")
	var trading := 0
	for i in 365:
		if cal.is_trading_day():
			trading += 1
		cal.advance()
	_check(trading >= 250 and trading <= 262, "Handelstage 2027 unplausibel: %d" % trading)


func _run(seed_value: int, years: int, quiet: bool) -> Dictionary:
	var w := GameWorld.new()
	w.setup(seed_value)
	var start_firms := w.active_companies().size()
	var firm_years := 0.0
	if not quiet:
		print("")
		print("=== Welt Seed %d, %d Jahre, %d Unternehmen ===" % [seed_value, years, start_firms])
		print("Jahr  Konjunktur   Lücke  Infl.  Zins  ALQ   %s      Kurs%%   Gesamt%%  Firmen Ins. IPO  Gewinn  Bewert." % StockExchange.INDEX_NAME)
	var prev_idx := w.exchange.index_level
	var prev_tr := w.exchange.tr_level
	var prev_cpi := w.macro.cpi
	var prev_ins := 0
	var prev_ipo := 0
	var yearly_infl: Array[float] = []
	for yi in years:
		var yr := w.calendar.year
		w.run_year()
		var n := w.active_companies().size()
		firm_years += n
		var infl := (w.macro.cpi / prev_cpi - 1.0) * 100.0
		yearly_infl.append(infl)
		if not quiet:
			var profit := 0
			for c in w.companies:
				for r in c.annual_reports:
					if int(r["year"]) == yr:
						profit += int(r["net_income"])
			print("%d  %-11s %5.1f  %5.1f  %4.2f  %4.1f  %7.0f  %6.1f   %6.1f    %3d   %2d   %2d   %5.1f   %4.2f" % [
				yr, w.macro.regime_name(), w.macro.output_gap, infl, w.macro.policy_rate,
				w.macro.unemployment, w.exchange.index_level,
				(w.exchange.index_level / prev_idx - 1.0) * 100.0,
				(w.exchange.tr_level / prev_tr - 1.0) * 100.0,
				n, w.insolvencies - prev_ins, w.ipos - prev_ipo,
				Money.eur(profit) / 1e9, w.exchange.valuation_ratio()])
		prev_idx = w.exchange.index_level
		prev_tr = w.exchange.tr_level
		prev_cpi = w.macro.cpi
		prev_ins = w.insolvencies
		prev_ipo = w.ipos

	var st := _stats(w, years, yearly_infl, firm_years)
	if not quiet:
		_print_stats(w, st)
	_check(w.max_balance_error == 0, "Bilanz geht nicht auf (max. Abweichung %d Cent)" % w.max_balance_error)
	w.dispose()
	return st


func _stats(w: GameWorld, years: int, yearly_infl: Array[float], firm_years: float) -> Dictionary:
	var idx := w.exchange.index_hist
	var tr := w.exchange.tr_hist
	var n := idx.size()
	var s := 0.0
	var s2 := 0.0
	var peak := 0.0
	var max_dd := 0.0
	var crashes := 0
	var in_crash := false
	for i in range(1, n):
		var r := log(idx[i] / idx[i - 1])
		s += r
		s2 += r * r
		peak = maxf(peak, tr[i])
		var dd := tr[i] / peak - 1.0
		max_dd = minf(max_dd, dd)
		if not in_crash and dd < -0.30:
			crashes += 1
			in_crash = true
		elif in_crash and dd > -0.10:
			in_crash = false
	var cnt := float(maxi(n - 1, 1))
	var vol := sqrt(maxf(s2 / cnt - pow(s / cnt, 2.0), 0.0) * 252.0)
	var tr_ann := pow(w.exchange.tr_level / 1000.0, 1.0 / years) - 1.0
	var px_ann := pow(w.exchange.index_level / 1000.0, 1.0 / years) - 1.0
	var infl_avg := 0.0
	var infl_min := 99.0
	var infl_max := -99.0
	for v in yearly_infl:
		infl_avg += v
		infl_min = minf(infl_min, v)
		infl_max = maxf(infl_max, v)
	infl_avg /= maxf(yearly_infl.size(), 1)
	var rate_min := 99.0
	var rate_max := -99.0
	for v in w.macro.hist_rate:
		rate_min = minf(rate_min, v)
		rate_max = maxf(rate_max, v)
	return {
		"tr_ann": tr_ann * 100.0, "px_ann": px_ann * 100.0, "vol": vol * 100.0,
		"max_dd": max_dd * 100.0, "crashes": crashes, "panics": w.exchange.panics,
		"recessions": w.macro.recessions, "infl_avg": infl_avg, "infl_min": infl_min,
		"infl_max": infl_max, "rate_min": rate_min, "rate_max": rate_max,
		"insolvency_rate": w.insolvencies / maxf(firm_years, 1.0) * 100.0,
		"insolvencies": w.insolvencies, "ipos": w.ipos, "years": years,
	}


func _print_stats(w: GameWorld, st: Dictionary) -> void:
	print("")
	print("--- Kennzahlen gegen Balancing-Ziele (DESIGN.md §13) ---")
	print("Index Gesamtrendite p. a.:  %5.1f %%   (Ziel 6–8)" % st["tr_ann"])
	print("Index Kursrendite p. a.:    %5.1f %%" % st["px_ann"])
	print("Index Volatilität p. a.:    %5.1f %%   (Ziel 15–20)" % st["vol"])
	print("Max. Drawdown:              %5.1f %%" % st["max_dd"])
	print("Crashs (> 30 %%):            %5d     (Ziel ~1 je 10–15 J.)" % st["crashes"])
	print("Panikphasen:                %5d" % st["panics"])
	print("Rezessionen:                %5d" % st["recessions"])
	print("Inflation Ø / min / max:    %5.1f / %.1f / %.1f %%   (Ziel Ø 2, 0–6)" % [st["infl_avg"], st["infl_min"], st["infl_max"]])
	print("Leitzins min / max:         %5.2f / %.2f %%" % [st["rate_min"], st["rate_max"]])
	print("Insolvenzquote p. a.:       %5.1f %%   (Ziel 1–3)  [%d Insolvenzen, %d IPOs]" % [st["insolvency_rate"], st["insolvencies"], st["ipos"]])
	print("Bilanzprüfung:              max. Abweichung %d Cent" % w.max_balance_error)

	print("")
	print("--- Branchen ---")
	print("Branche        Firmen  HHI    EBIT-Marge Ø   Aktien-Vola Median")
	for ind in w.industries:
		var margins: Array[float] = []
		for c in w.companies:
			if c.industry != ind:
				continue
			for r in c.annual_reports:
				margins.append(float(r["ebit_margin"]))
		var mavg := 0.0
		for v in margins:
			mavg += v
		mavg /= maxf(margins.size(), 1)
		var vols: Array[float] = []
		for s in w.exchange.stocks:
			if s.company.industry == ind and s.closes.size() > 252:
				vols.append(s.realized_vol())
		vols.sort()
		var vmed := vols[vols.size() / 2] if not vols.is_empty() else 0.0
		print("%-14s %4d   %5.0f   %6.1f %%       %5.1f %%" % [ind.name, ind.companies.size(), ind.hhi(), mavg * 100.0, vmed * 100.0])

	print("")
	print("--- Börse am Ende ---")
	print("Ticker Name                    Kurs     Fair    KGV   Div.-R.  Marktkap.     Anteil")
	for s in w.exchange.listed_stocks():
		var c := s.company
		var eps := s.e_smooth / float(c.shares_outstanding)
		var pe := s.price / eps if eps > 0.0 else 0.0
		var dy := 0.0
		if not s.dividends.is_empty():
			dy = float(s.dividends[-1]["dps"]) / s.price * 100.0
		print("%-6s %-22s %8.2f %8.2f %5.1f  %5.1f %%  %-12s %5.1f %%" % [
			s.ticker, c.name.left(22), s.price, s.fv, pe, dy,
			Money.fmt_big(s.market_cap()), c.market_share * 100.0])

	var shown := 0
	print("")
	print("--- Letzte Meldungen ---")
	for i in range(w.news.size() - 1, -1, -1):
		var item: Dictionary = w.news[i]
		if item["kind"] == "zins":
			continue
		print("%s  %s" % [item["date"], item["text"]])
		shown += 1
		if shown >= 8:
			break


func _print_aggregate(all: Array[Dictionary]) -> void:
	print("")
	print("=== Mittelwerte über %d Welten ===" % all.size())
	print("Seed  Gesamt%%  Vola%%  MaxDD%%  Crashs  Rezess.  InflØ  Insolv.%%")
	var keys := ["tr_ann", "vol", "max_dd", "crashes", "recessions", "infl_avg", "insolvency_rate"]
	var sums := {}
	for k in keys:
		sums[k] = 0.0
	for i in all.size():
		var st: Dictionary = all[i]
		print("%3d   %6.1f  %5.1f  %6.1f   %4d    %4d    %4.1f   %5.1f" % [i, st["tr_ann"], st["vol"], st["max_dd"], st["crashes"], st["recessions"], st["infl_avg"], st["insolvency_rate"]])
		for k in keys:
			sums[k] = float(sums[k]) + float(st[k])
	var n := float(all.size())
	print("Ø     %6.1f  %5.1f  %6.1f   %4.1f    %4.1f    %4.1f   %5.1f" % [
		sums["tr_ann"] / n, sums["vol"] / n, sums["max_dd"] / n, sums["crashes"] / n,
		sums["recessions"] / n, sums["infl_avg"] / n, sums["insolvency_rate"] / n])
