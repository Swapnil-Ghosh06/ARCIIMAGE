class_name BrainViews
extends RefCounted
## Pure conversions from the fight to the brain's inputs (same encodings as web/src/main.js).

const ALLIES := 4

## Where p stands relative to a facing: 0 in front, 1 to the side, 2 behind.
static func sector(from: Vector3, yaw: float, p: Vector3) -> int:
	var rel := absf(angle_difference(yaw, atan2(p.x - from.x, p.z - from.z)))
	return 0 if rel < 1.0 else (1 if rel < 2.2 else 2)

## A roll relative to the dragon: 0 left, 1 right, 2 away, 3 toward.
static func dodge_dir(dragon_pos: Vector3, player_pos: Vector3, roll_dir: Vector3) -> int:
	var to_p := atan2(player_pos.x - dragon_pos.x, player_pos.z - dragon_pos.z)
	var rel := angle_difference(to_p, atan2(roll_dir.x, roll_dir.z))
	if absf(rel) < 0.8:
		return 2
	if absf(rel) > 2.3:
		return 3
	return 0 if rel > 0.0 else 1

## 4 allies x [alive, distance, sector, hp fraction], in ally_index order; missing allies count as down.
static func views(dragon: Node3D, heroes: Array) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(ALLIES * 4)
	v.fill(0.0)
	var dp := dragon.global_position if dragon.is_inside_tree() else dragon.position
	for h in heroes:
		var i: int = h.ally_index
		if i < 0 or i >= ALLIES:
			continue
		var hp: Vector3 = h.global_position if h.is_inside_tree() else h.position
		v[i * 4] = 0.0 if h.state == &"dead" else 1.0
		v[i * 4 + 1] = Vector2(hp.x - dp.x, hp.z - dp.z).length()
		v[i * 4 + 2] = sector(dp, dragon.rotation.y, hp)
		v[i * 4 + 3] = h.vitals.hp / h.vitals.max_hp
	return v
