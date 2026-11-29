class_name SaveGame
extends RefCounted
## Speichern per Wiederholung: Die Simulation ist deterministisch. Gespeichert werden
## nur Seed, Spielername, alle Spieleraktionen mit Tag und der aktuelle Tag.
## Beim Laden wird die Welt neu aufgebaut und bis zum gespeicherten Tag nachgerechnet.
## Hinweis: Spielstände gelten nur für dieselbe Spielversion (SAVE_VERSION).

const SAVE_VERSION := 4
const SAVE_DIR := "user://saves"


static func save(w: GameWorld, slot: String) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var data := {
		"version": SAVE_VERSION, "seed": w.world_seed, "player": w.player.name,
		"day": w.calendar.day_index, "date": w.calendar.date_de(),
		"net_worth": Money.eur(w.player.net_worth(w)),
		"saved_at": Time.get_datetime_string_from_system(),
		"actions": w.action_log,
		"test_start": w.test_start,
	}
	var path := "%s/%s.json" % [SAVE_DIR, slot]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "msg": "Speichern fehlgeschlagen: " + error_string(FileAccess.get_open_error())}
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return {"ok": true, "msg": "Gespeichert: %s (%s)" % [slot, w.calendar.date_de()]}


static func list_saves() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	for fn in dir.get_files():
		if not fn.ends_with(".json"):
			continue
		var d := GameWorld._load(SAVE_DIR + "/" + fn)
		if d.is_empty():
			continue
		d["slot"] = fn.get_basename()
		out.append(d)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.get("saved_at", "")) > str(b.get("saved_at", "")))
	return out


## Baut die Welt aus einem Spielstand neu auf. Gibt null zurück, wenn der Stand ungültig ist.
static func load_slot(slot: String) -> GameWorld:
	var d := GameWorld._load("%s/%s.json" % [SAVE_DIR, slot])
	if d.is_empty() or int(d.get("version", 0)) != SAVE_VERSION:
		return null
	return replay(int(d["seed"]), str(d["player"]), d["actions"], int(d["day"]), bool(d.get("test_start", false)))


static func replay(seed_value: int, p_name: String, actions: Array, target_day: int, p_test_start: bool = false) -> GameWorld:
	var w := GameWorld.new()
	w.setup(seed_value)
	w.add_player(p_name, "res://data", p_test_start)
	w.replaying = true
	for a in actions:
		var ad: Dictionary = a
		var day := int(ad["day"])
		while w.calendar.day_index < day:
			w.step_day()
		w.act(str(ad["type"]), ad["p"])
		w.action_log.append({"day": day, "type": ad["type"], "p": ad["p"]})
	while w.calendar.day_index < target_day:
		w.step_day()
	w.replaying = false
	return w
