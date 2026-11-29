class_name CompanyAI
extends RefCounted
## Quartalsentscheidungen der KI-Unternehmen: Preis, Kapazität, Personal, Budgets.
## Die verdeckte Managementqualität bestimmt, wie viel Rauschen in den Entscheidungen steckt.
## Später steuert der Schwierigkeitsgrad zusätzlich Planungshorizont und Reaktionszeit.


static func decide_quarter(c: Company, ind: Industry, macro: Macro, rng: SimRng, month_index: int) -> void:
	var noise := 1.0 - c.mgmt
	var forecast := maxf(c.avg_demand(3), 1.0)
	var inv_months := c.inventory_units / forecast
	var util := c.avg_util(3)

	# --- Preis: Aufschlag auf Stückkosten bei Normalauslastung
	var adj := 0.0
	if util > 0.95 and inv_months < ind.inventory_months * 0.7:
		adj += 0.015
	elif inv_months > ind.inventory_months * 1.8 or util < 0.6:
		adj -= 0.015
	adj += (c.markup_target - c.markup) * 0.15
	adj += rng.normal(0.0, 0.01 * noise)
	c.markup = clampf(c.markup + adj, 0.02, c.markup_target * 2.0 + 0.1)
	var wanted := c.unit_cost_normal(macro) * (1.0 + c.markup)
	c.price = clampf(wanted, c.price * 0.93, c.price * 1.10)

	# --- Kapazität: Nachfrage im Verhältnis zur Kapazität
	var cap_total := c.capacity + c.pending_units()
	var load := c.avg_demand(3) / maxf(cap_total, 1.0)
	var aggr: float = c.strat["expansion"]
	if load > 0.92 and c.pending.is_empty():
		var frac := clampf(load - 0.85, 0.03, 0.15) * aggr
		frac *= maxf(0.2, 1.0 + rng.normal(0.0, 0.3 * noise))
		var units := c.capacity * frac
		var capex := Money.c(units * c.cap_cost_unit * macro.cpi)
		var funds := c.cash - c.min_cash() + c.credit_headroom()
		if c.leverage() < 2.5 and funds > capex:
			c.expand(units, macro, month_index)
			c.manage_liquidity()
	elif load < 0.62 and c.pending.is_empty() and c.capacity > c.cap0 * 0.2:
		c.reduce(c.capacity * 0.07, macro)
	c.adjust_employees(macro)

	# --- Budgets für Marketing und Forschung
	var stress := c.cash < c.min_cash() and c.credit_headroom() < c.min_cash()
	var cut := 0.7 if stress else 1.0
	c.marketing_rate = ind.cost_marketing * float(c.strat["marketing_mult"]) * cut
	c.rnd_rate = ind.cost_rnd * float(c.strat["rnd_mult"]) * cut
