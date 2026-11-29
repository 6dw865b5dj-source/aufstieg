class_name SimRng
extends RefCounted
## Zentraler Zufallsgenerator. Ein Seed ergibt bei gleichen Entscheidungen
## immer dieselbe Welt – Voraussetzung für reproduzierbare Tests.

var _rng := RandomNumberGenerator.new()


func _init(seed_value: int = 1) -> void:
	_rng.seed = seed_value


func uniform() -> float:
	return _rng.randf()


func range_f(a: float, b: float) -> float:
	return _rng.randf_range(a, b)


func range_i(a: int, b: int) -> int:
	return _rng.randi_range(a, b)


func normal(mean: float = 0.0, sd: float = 1.0) -> float:
	return _rng.randfn(mean, sd)


func chance(p: float) -> bool:
	return _rng.randf() < p


func pick(arr: Array) -> Variant:
	return arr[_rng.randi_range(0, arr.size() - 1)]


func get_state() -> int:
	return _rng.state


func set_state(s: int) -> void:
	_rng.state = s
