class_name Markets
extends RefCounted
## Alle Anlageklassen außer Einzelaktien: ETFs, Staats- und Firmenanleihen,
## Rohstoff-ETCs, Kryptowährungen und Optionsscheine.
## Eigener Zufallsgenerator, damit die Aktienwelt davon unberührt bleibt.
## Ereignisse (Kupons, Ausschüttungen, Fälligkeiten, Ausfälle) landen in events.

var rng: SimRng
var instruments: Array[Instrument] = []
var by_ticker: Dictionary = {}
var etfs: Array[EtfInstrument] = []
var bonds: Array[BondInstrument] = []
var commodities: Array[CommodityEtc] = []
var coins: Array[CryptoCoin] = []
var warrants: Array[WarrantInstrument] = []
var events: Array[Dictionary] = []
var bond_mood := 0.0  ## Abweichung der langfristigen Zinserwartung (Prozentpunkte)
var _coin_pool: Array = []
var _last_dist_month := 0
var _last_issue_quarter := -1
var _warrant_seq := 1
var _tenors: Array = []
var _corp_count := 6
var _warrant_und := 4
var _vol_cache: Dictionary = {}  ## Basiswert -> implizite Volatilität (je Handelstag neu)
var _vol_cache_day := -1


func setup(w: GameWorld) -> void:
	rng = SimRng.new(w.world_seed * 31 + 7)
	var d: Dictionary = GameWorld._load("res://data/markets.json")
	for e in d["etfs"]:
		var ed: Dictionary = e
		var etf := EtfInstrument.new()
		etf.ticker = ed["ticker"]
		etf.display_name = ed["name"]
		etf.industry_id = ed["industry"]
		etf.index_name = ed["index"]
		etf.ter = ed["ter"]
		etf.price = 100.0
		etf.prev_close = 100.0
		_add(etf)
		etfs.append(etf)
	for c in d["commodities"]:
		var cd: Dictionary = c
		var etc := CommodityEtc.new()
		etc.ticker = cd["ticker"]
		etc.display_name = cd["name"]
		etc.setup(cd["commodity"], float(cd["price"]), w.macro)
		etc.roll = cd["roll"]
		etc.vol = cd["vol"]
		etc.mood_beta = cd["mood_beta"]
		etc.description = cd["description"]
		etc.collateral_rate = cd["collateral"]
		if cd["private"]:
			etc.tax_class = Instrument.TaxClass.PRIVAT
		_add(etc)
		commodities.append(etc)
	for c in d["coins"]:
		_add_coin(c, w.calendar.day_index)
	_coin_pool = d["new_coins"]
	_tenors = d["gov_bond_tenors"]
	_corp_count = int(d["corporate_bond_issuers"])
	_warrant_und = int(d["warrant_underlyings"])
	var day := w.calendar.day_index
	for t in _tenors:
		_issue_gov(w, int(t), day)
	var top := w.exchange.listed_stocks()
	top.sort_custom(func(a: Stock, b: Stock) -> bool: return a.market_cap() > b.market_cap())
	for i in mini(_corp_count, top.size()):
		_issue_corporate(w, top[i].company, 4 + (i % 4), day)
	_issue_warrants(w, 3)
	_issue_warrants(w, 9)
	_last_issue_quarter = w.calendar.year * 4 + w.calendar.quarter()
	_last_dist_month = w.calendar.year * 12 + w.calendar.month


func _add(inst: Instrument) -> void:
	instruments.append(inst)
	by_ticker[inst.ticker] = inst


func listed(kind: String) -> Array[Instrument]:
	var out: Array[Instrument] = []
	for i in instruments:
		if i.listed and i.kind == kind:
			out.append(i)
	return out


# ================================================================ Zinsstruktur

## Rendite einer Staatsanleihe mit Restlaufzeit t (Jahre) in Prozent
func gov_yield(t: float, macro: Macro) -> float:
	var short := macro.policy_rate
	var neutral := macro.r_star + macro.pi_target + bond_mood
	var term_premium := 1.5 * (1.0 - exp(-t / 7.0))
	return short + (neutral + term_premium - short) * (1.0 - exp(-t / 3.0))


func _issue_gov(w: GameWorld, years: int, day: int) -> BondInstrument:
	var b := BondInstrument.new()
	var y := gov_yield(years, w.macro)
	b.setup(null, maxf(0.0, snappedf(y, 0.125)), day, years)
	var yy := SimCalendar.date_str(b.maturity_day).right(4)
	b.ticker = "NL%s-%dJ" % [yy.right(2), years]
	b.display_name = "%s %s %s (%d J.)" % [w.country.name, Money.pct(b.coupon, 3), yy, years]
	b.reprice(day, y)
	b.prev_close = b.price
	_add(b)
	bonds.append(b)
	return b


func _issue_corporate(w: GameWorld, c: Company, years: int, day: int) -> BondInstrument:
	var b := BondInstrument.new()
	var t := float(years)
	var spread := 0.4 + 0.5 * c.credit_spread()
	b.setup(c, maxf(0.0, snappedf(gov_yield(t, w.macro) + spread, 0.125)), day, years)
	var yy := SimCalendar.date_str(b.maturity_day).right(4)
	b.ticker = "%s-%s" % [c.ticker, yy.right(2)]
	if by_ticker.has(b.ticker):
		b.ticker += "B"
	b.display_name = "%s %s %s" % [c.name, Money.pct(b.coupon, 3), yy]
	b.reprice(day, gov_yield(t, w.macro))
	b.prev_close = b.price
	_add(b)
	bonds.append(b)
	return b


# ================================================================ Optionsscheine

func _underlyings(w: GameWorld) -> Array[String]:
	var out: Array[String] = [StockExchange.INDEX_NAME]
	var top := w.exchange.listed_stocks()
	top.sort_custom(func(a: Stock, b: Stock) -> bool: return a.market_cap() > b.market_cap())
	for i in mini(_warrant_und, top.size()):
		out.append(top[i].ticker)
	return out


func underlying_price(w: GameWorld, und: String) -> float:
	if und == StockExchange.INDEX_NAME:
		return w.exchange.index_level
	var s: Stock = w.exchange.by_ticker.get(und)
	if s == null:
		return 0.0
	return s.price if s.listed else s.final_price


func _underlying_vol(w: GameWorld, und: String) -> float:
	var v := 0.0
	if und == StockExchange.INDEX_NAME:
		var h := w.exchange.index_hist
		var n := h.size()
		var s := 0.0
		var s2 := 0.0
		var cnt := 0
		for i in range(maxi(1, n - 60), n):
			var r := log(h[i] / h[i - 1])
			s += r
			s2 += r * r
			cnt += 1
		if cnt >= 10:
			v = sqrt(maxf(s2 / cnt - pow(s / cnt, 2.0), 0.0) * 252.0)
		else:
			v = 0.16
	else:
		var st: Stock = w.exchange.by_ticker.get(und)
		v = st.recent_vol(60) if st != null else 0.3
		if v <= 0.0:
			v = st.idio_daily * sqrt(252.0) * 1.2 if st != null else 0.3
	return maxf(v * 1.1, 0.12)


func _issue_warrants(w: GameWorld, months: int) -> void:
	var day := w.calendar.day_index
	var expiry := day + roundi(months * 30.44)
	for und in _underlyings(w):
		var s := underlying_price(w, und)
		if s <= 0.0:
			continue
		var is_index := und == StockExchange.INDEX_NAME
		var step := 10.0 if is_index else (1.0 if s >= 20.0 else 0.5)
		for m in [0.9, 1.0, 1.1]:
			for call in [true, false]:
				var wr := WarrantInstrument.new()
				wr.underlying = und
				wr.is_call = call
				wr.strike = maxf(step, snappedf(s * float(m), step))
				wr.expiry_day = expiry
				wr.ratio = 0.01 if is_index else 0.1
				wr.ticker = "OS%04d" % _warrant_seq
				_warrant_seq += 1
				wr.display_name = "%s %s %s · %s" % ["Call" if call else "Put", und,
						Money.num(wr.strike, 0 if step >= 1.0 else 2), SimCalendar.date_str(expiry).right(7)]
				_price_warrant(w, wr)
				wr.prev_close = wr.price
				_add(wr)
				warrants.append(wr)


func _price_warrant(w: GameWorld, wr: WarrantInstrument) -> void:
	var day := w.calendar.day_index
	if day != _vol_cache_day:
		_vol_cache.clear()
		_vol_cache_day = day
	if not _vol_cache.has(wr.underlying):
		_vol_cache[wr.underlying] = _underlying_vol(w, wr.underlying)
	var s := underlying_price(w, wr.underlying)
	var q := 0.03 if wr.underlying == StockExchange.INDEX_NAME else 0.02
	wr.reprice(maxf(s, 0.0001), day, w.macro.policy_rate / 100.0, q, float(_vol_cache[wr.underlying]))


# ================================================================ Krypto

func _add_coin(c: Dictionary, day: int) -> CryptoCoin:
	var coin := CryptoCoin.new()
	coin.ticker = c["ticker"]
	coin.display_name = c["name"]
	coin.price = c["price"]
	coin.prev_close = coin.price
	coin.ath = coin.price
	coin.vol = c["vol"]
	coin.beta = c["beta"]
	coin.trend = c["trend"]
	coin.spread = c["spread"]
	coin.volume = c["volume"]
	coin.supply = c["supply"]
	coin.launch_day = day
	_add(coin)
	coins.append(coin)
	return coin


## Jeden Kalendertag (Krypto kennt keine Börsenzeiten)
func step_crypto(w: GameWorld, trading: bool) -> void:
	var m := w.exchange.last_m if trading else 0.0
	var day := w.calendar.day_index
	for coin in coins:
		if not coin.listed:
			continue
		if coin.step(rng, m):
			coin.listed = false
			coin.final_price = coin.price
			events.append({"type": "delisted", "ticker": coin.ticker, "amount": coin.price,
					"text": "Das Krypto-Projekt %s (%s) wurde eingestellt – der Coin ist praktisch wertlos." % [coin.display_name, coin.ticker]})
		coin.push_close(day)
	# Neue Coins
	if w.calendar.day == 1 and listed("krypto").size() < 8 and rng.chance(0.04):
		var pool: Array = []
		for p in _coin_pool:
			if not by_ticker.has(str(p[1])):
				pool.append(p)
		if not pool.is_empty():
			var pick: Array = rng.pick(pool)
			var c := _add_coin({"ticker": pick[1], "name": pick[0], "price": snappedf(rng.range_f(0.05, 3.0), 0.0001),
					"vol": rng.range_f(1.1, 1.5), "beta": rng.range_f(1.5, 2.2), "trend": rng.range_f(-0.0006, 0.0002),
					"spread": 0.01, "volume": 5e5, "supply": rng.range_f(1e8, 5e9)}, day)
			c.phase = CryptoCoin.Phase.HYPE
			events.append({"type": "news", "ticker": c.ticker,
					"text": "Neuer Coin an der Kryptobörse: %s (%s)." % [c.display_name, c.ticker]})
	# Hackerangriff auf die Kryptobörse (~0,7 % pro Jahr)
	if rng.chance(0.00002):
		events.append({"type": "hack", "ticker": "",
				"text": "Hackerangriff auf die Kryptobörse KryptoMarkt! Kundenbestände auf der Börse wurden gestohlen."})


# ================================================================ Börsentage

func step_trading(w: GameWorld) -> void:
	var day := w.calendar.day_index
	var mc := w.macro
	# Zinsstimmung (langfristige Erwartungen schwanken)
	bond_mood = bond_mood * 0.995 + rng.normal(0.0, 0.5 * sqrt(1.0 - 0.995 * 0.995))

	# ETFs inkl. vierteljährlicher Ausschüttung (Jan, Apr, Jul, Okt)
	var mkey := w.calendar.year * 12 + w.calendar.month
	var dist_now := mkey != _last_dist_month and (w.calendar.month - 1) % 3 == 0
	for etf in etfs:
		etf.step(w.exchange.ratios)
		if dist_now:
			var dist := etf.distribute(day)
			if dist > 0.0:
				events.append({"type": "distribution", "ticker": etf.ticker, "amount": dist})
	if dist_now:
		_last_dist_month = mkey

	# Anleihen: Bewertung, Kupons, Fälligkeit, Ausfälle, Neuemissionen
	for b in bonds:
		if not b.listed:
			continue
		if b.issuer != null and not b.issuer.active and not b.defaulted:
			b.defaulted = true
			b.default_day = day
			b.price = b.recovery * 100.0
			events.append({"type": "news", "ticker": b.ticker,
					"text": "Zahlungsausfall: Die Anleihe %s wird nach der Insolvenz des Emittenten nicht bedient." % b.display_name})
		if b.defaulted:
			if day >= b.default_day + 60:
				b.listed = false
				events.append({"type": "redemption", "ticker": b.ticker, "amount": b.recovery * 100.0,
						"text": "Insolvenzquote für %s: %s %% des Nennwerts." % [b.ticker, Money.num(b.recovery * 100.0, 0)]})
			continue
		b.reprice(day, gov_yield(b.years_left(day), mc))
		if day >= b.next_coupon_day and b.next_coupon_day < b.maturity_day - 5:
			events.append({"type": "coupon", "ticker": b.ticker, "amount": b.coupon})
			b.advance_coupon()
			b.reprice(day, gov_yield(b.years_left(day), mc))
		if day >= b.maturity_day:
			b.listed = false
			events.append({"type": "redemption", "ticker": b.ticker, "amount": 100.0 + b.coupon,
					"text": "Anleihe %s fällig: Rückzahlung 100 %% plus letzter Kupon." % b.display_name})
			if b.issuer == null:
				_issue_gov(w, int(roundf((b.maturity_day - b.issue_day) / BondInstrument.YEAR)), day)
			elif b.issuer.active:
				_issue_corporate(w, b.issuer, 6, day)

	# Rohstoffe
	for etc in commodities:
		etc.step(mc, w.exchange.last_mood_change, rng)

	# Optionsscheine: Bewertung, Fälligkeit, neue Serien je Quartal
	for wr in warrants:
		if not wr.listed:
			continue
		_price_warrant(w, wr)
		if day >= wr.expiry_day:
			wr.listed = false
			var pay := wr.intrinsic(wr.spot)
			wr.final_price = pay
			events.append({"type": "expiry", "ticker": wr.ticker, "amount": pay})
	# Abgelaufene Scheine nach 30 Tagen aus der Liste entfernen
	var keep: Array[WarrantInstrument] = []
	for wr in warrants:
		if wr.listed or day <= wr.expiry_day + 30:
			keep.append(wr)
		else:
			instruments.erase(wr)
			by_ticker.erase(wr.ticker)
	warrants = keep
	var qkey := w.calendar.year * 4 + w.calendar.quarter()
	if qkey != _last_issue_quarter:
		_last_issue_quarter = qkey
		_issue_warrants(w, 6)

	for inst in instruments:
		if inst.listed and not inst.trades_daily:
			inst.push_close(day)


func dispose() -> void:
	instruments.clear()
	by_ticker.clear()
	etfs.clear()
	bonds.clear()
	commodities.clear()
	coins.clear()
	warrants.clear()
