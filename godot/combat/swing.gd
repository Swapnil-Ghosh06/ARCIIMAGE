class_name Swing
extends RefCounted
## One attack in progress: when its hitbox is live, and which targets it already hit.

const ACTIVE := 0.12
var attack: Dictionary
var _hit := {}

func begin(a: Dictionary) -> void:
	attack = a
	_hit.clear()

## progress is 0..1 through the clip.
func is_active(progress: float) -> bool:
	return progress >= attack.hit_at and progress <= attack.hit_at + ACTIVE

## True the first time a target is hit in this swing, however many of its shapes overlap.
func register_hit(target_id: int) -> bool:
	if _hit.has(target_id):
		return false
	_hit[target_id] = true
	return true
