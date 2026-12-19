class_name FakeMind
extends RefCounted
## Test double for the brain backend: records every call and returns a scripted decision.

var calls: Array = []
var next_decision := -1
var journal_data := { attempts = 0, wins = 0, lines = [] }

func decide(views: PackedFloat32Array) -> int:
	calls.append([&"decide", views])
	return next_decision
func reward(r: float) -> void: calls.append([&"reward", r])
func observe_damage(ally: int, amount: float) -> void: calls.append([&"observe_damage", ally, amount])
func observe_heal(ally: int, amount: float) -> void: calls.append([&"observe_heal", ally, amount])
func observe_dodge(dir: int) -> void: calls.append([&"observe_dodge", dir])
func observe_sector(sector: int) -> void: calls.append([&"observe_sector", sector])
func note_hit(kind: int) -> void: calls.append([&"note_hit", kind])
func end_attempt(dragon_won: bool) -> void: calls.append([&"end_attempt", dragon_won])
func journal() -> Dictionary: return journal_data
func forget() -> void: calls.append([&"forget"])

func count(method: StringName) -> int:
	return calls.filter(func(c): return c[0] == method).size()

func find(method: StringName) -> Array:
	return calls.filter(func(c): return c[0] == method)
