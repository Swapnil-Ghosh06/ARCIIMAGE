class_name LocalBackend
extends RefCounted
## Stand-in brain for the editor and tests (no browser): picks attacks at random and counts attempts.

var attempts := 0
var wins := 0

func decide(views: PackedFloat32Array) -> int:
	var alive: Array[int] = []
	for i in views.size() / 4:
		if views[i * 4] > 0.5:
			alive.append(i)
	if alive.is_empty():
		return -1
	return (randi() % 5) | (alive.pick_random() << 4) | ((randi() % 3) << 8)

func reward(_r: float) -> void: pass
func observe_damage(_ally: int, _amount: float) -> void: pass
func observe_heal(_ally: int, _amount: float) -> void: pass
func observe_dodge(_dir: int) -> void: pass
func observe_sector(_sector: int) -> void: pass
func note_hit(_kind: int) -> void: pass

func end_attempt(dragon_won: bool) -> void:
	attempts += 1
	if dragon_won:
		wins += 1

func journal() -> Dictionary:
	return { attempts = attempts, wins = wins, lines = [] }

func forget() -> void:
	attempts = 0
	wins = 0
