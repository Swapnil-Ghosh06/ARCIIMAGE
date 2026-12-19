class_name Companion
extends CharacterBody3D
## A squad mate run by simple role AI (same roles and numbers as the Three.js game):
## brute = Barbarian (melee), healer = Mage (heals, else bolts), ranger = Rogue (arrows).
## Every companion steps out of a telegraph after a short, human-like reaction time.

signal damaged(amount: int)
signal downed
signal revived

const ROLES := {
	&"brute": { hero = "Barbarian", hp = 190.0, react = 0.35, slot = Vector2(-1.8, -1.4), ally = 1, height = 1.95 },
	&"healer": { hero = "Mage", hp = 110.0, react = 0.25, slot = Vector2(1.8, -2.4), ally = 2, height = 1.85 },
	&"ranger": { hero = "Rogue", hp = 120.0, react = 0.2, slot = Vector2(0.2, -3.6), ally = 3, height = 1.85 },
}
const FLEE_SPEED := 6.4
const HEAL_AMOUNT := 45.0
const HEAL_RANGE := 11.0
const HEAL_BELOW := 0.7
const REVIVE_FRACTION := 0.45
const CLEAVE := { dmg = 34, radius = 4.0, cd = 12.0 } # the barbarian's ember cleave
const HEX_EVERY := 4 # every 4th rogue shot is a hex bolt

@export var role: StringName = &"brute"
var leader: Node3D # the player: companions hold a slot behind them when there is nothing to fight
var ally_index := 1
var display_name := ""
var vitals: Vitals
var state: StringName = &"free" # free | cast | hit | dead
var face_yaw := 0.0
var model: Node3D

var _cfg: Dictionary
var _ap: AnimationPlayer
var _cd := 0.0
var _heal_cd := 2.0
var cleave_cd := 5.0
var cleaves := 0
var _shots := 0
var _timer := 0.0
var _danger_t := 0.0
var _swing := 0
var _strafe := 1.0
var _cast := &""
var _cast_dur := 1.0
var _fired := false
var _target: Node3D
var _heal_target: Node3D
var _knock := Vector3.ZERO
var _loop := &""

func _ready() -> void:
	_cfg = ROLES[role]
	ally_index = _cfg.ally
	display_name = _cfg.hero
	vitals = Vitals.new(_cfg.hp)
	_cd = randf()
	_strafe = 1.0 if randf() < 0.5 else -1.0
	model = load("res://assets/heroes/%s.scn" % _cfg.hero.to_lower()).instantiate()
	model.name = "Model"
	add_child(model)
	_fit_height(_cfg.height)
	_ap = model.get_node("AnimationPlayer")
	for n in [&"Idle", &"Running_A"]:
		if _ap.has_animation(n):
			_ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	_play_loop(&"Idle")

func _physics_process(dt: float) -> void:
	_cd -= dt
	_heal_cd -= dt
	cleave_cd -= dt
	_timer -= dt
	velocity.x = 0.0
	velocity.z = 0.0
	if state == &"cast" and not _fired and _danger(): # a cast that has not landed yet is dropped to dodge
		_danger_t += dt
		if _danger_t > _cfg.react:
			state = &"free"
			_loop = &""
	if state == &"cast":
		_cast_tick()
		if _timer <= 0.0:
			state = &"free"
		elif _target:
			_face(_target.global_position, 8.0, dt)
	elif state == &"hit":
		if _timer <= 0.0:
			state = &"free"
	elif state == &"free":
		_think(dt)
	velocity += _knock
	_knock *= pow(0.02, dt)
	velocity.y = -2.0 if is_on_floor() else velocity.y - 20.0 * dt
	move_and_slide()
	model.rotation.y = face_yaw
	if state == &"free":
		_play_loop(&"Running_A" if Vector2(velocity.x, velocity.z).length() > 0.6 else &"Idle")

func _think(dt: float) -> void:
	var danger := _danger()
	_danger_t = _danger_t + dt if danger else 0.0
	if danger and _danger_t > _cfg.react:
		_flee(danger)
		return
	var target := _pick_target()
	if target == null:
		_follow(dt)
		return
	var d := _edge(target)
	if role == &"healer" and _heal_cd <= 0.0:
		var hurt := _most_hurt()
		if hurt:
			if _flat(hurt.global_position).distance_to(_flat(global_position)) > HEAL_RANGE:
				_go_to(hurt.global_position, 5.2, dt)
				return
			_heal_target = hurt
			_heal_cd = 7.5
			_start_cast(&"Spellcast_Raise", &"heal", 1.2)
			return
	if role == &"brute":
		if d > 1.5:
			_go_to(target.global_position, 5.6, dt)
			return
		_face(target.global_position, 10.0, dt)
		if cleave_cd <= 0.0:
			cleave_cd = CLEAVE.cd
			_target = target
			_start_cast(&"2H_Melee_Attack_Spin", &"cleave", 1.1)
			return
		if _cd <= 0.0:
			_swing ^= 1
			_target = target
			_cd = 1.5 + randf() * 0.4
			_start_cast(&"Dualwield_Melee_Attack_Slice" if _swing else &"Dualwield_Melee_Attack_Chop", &"melee", 1.15)
		return
	# ranged roles hold a band of distance and circle the target
	var want := 9.0 if role == &"healer" else 11.5
	_face(target.global_position, 8.0, dt)
	if d > want + 2.5:
		_go_to(target.global_position, 5.2, dt)
		return
	if _cd <= 0.0: # shoot whenever ready, even too close: backing off must never stop the damage
		_target = target
		if role == &"healer":
			_cd = 2.4 + randf() * 0.6
			_start_cast(&"Spellcast_Shoot", &"bolt", 1.2)
		else:
			_cd = 1.5 + randf() * 0.4
			_shots += 1
			_start_cast(&"1H_Ranged_Shoot", &"hex" if _shots % HEX_EVERY == 0 else &"arrow", 1.3)
		return
	if d < want - 3.0:
		_move(_flat(global_position - target.global_position).normalized(), 4.5, false)
		return
	if randf() < dt * 0.3:
		_strafe = -_strafe
	var to := _flat(target.global_position - global_position).normalized()
	_move(Vector3(to.z, 0.0, -to.x) * _strafe, 2.2, false)

func _start_cast(clip: StringName, what: StringName, speed: float) -> void:
	state = &"cast"
	_cast = what
	_fired = false
	_loop = &""
	_cast_dur = _play_once(clip, speed)
	_timer = _cast_dur

## The effect lands 45% into the animation.
func _cast_tick() -> void:
	if _fired or 1.0 - _timer / _cast_dur < 0.45:
		return
	_fired = true
	match _cast:
		&"melee":
			if is_instance_valid(_target) and _target.state != &"dead":
				var reach := 1.9 + (0.6 if _target.radius > 2.0 else 0.0)
				Sfx.play(&"swing", global_position + Vector3(0, 1, 0), -6.0, 0.85)
				if _edge(_target) <= reach:
					_target.on_hit(roundi(17.0 + randf() * 6.0), self)
		&"heal":
			var h := _heal_target
			if is_instance_valid(h) and h.state != &"dead":
				var amt := minf(HEAL_AMOUNT, h.vitals.max_hp - h.vitals.hp)
				h.vitals.hp += amt
				Mind.observe_heal(ally_index, amt)
				Sfx.play(&"heal", h.global_position, -2.0)
				Feel.number(h.global_position + Vector3(0, 2, 0), "+%d" % roundi(amt), &"heal")
		&"cleave":
			var at := global_position
			Feel.ring(at, CLEAVE.radius, Color(1, 0.45, 0.12, 0.85))
			Sfx.play(&"slam", at, -2.0, 1.3)
			cleaves += 1
			for h in get_tree().get_nodes_in_group(&"hurtable"):
				if h.get(&"state") != &"dead" and _edge(h) <= CLEAVE.radius:
					h.on_hit(CLEAVE.dmg, self)
		&"bolt", &"arrow", &"hex":
			if is_instance_valid(_target):
				var fwd := Vector3(sin(face_yaw), 0.0, cos(face_yaw))
				var from := global_position + fwd * 0.6 + Vector3(0, 1.3, 0)
				var bolt := _cast != &"arrow"
				Sfx.play(&"bolt" if bolt else &"arrow", from, -4.0)
				var dmg := 15.0 if _cast == &"bolt" else (24.0 if _cast == &"hex" else 12.0)
				Projectile.shoot(get_parent(), from, _target, dmg, 20.0 if bolt else 34.0, self, _cast)

## Damage from an enemy. Companions do not guard or roll: they dodge by running out of telegraphs.
func receive_hit(dmg: int, from: Vector3, knock: float, _unblockable: bool) -> bool:
	if state == &"dead":
		return false
	var applied := vitals.take(float(dmg))
	var away := _flat(global_position - from)
	if knock > 0.0 and away.length() > 0.01:
		_knock = away.normalized() * knock
	damaged.emit(applied)
	Feel.number(global_position + Vector3(0, 2, 0), str(applied), &"taken")
	if vitals.hp <= 0.0:
		state = &"dead"
		_loop = &""
		_play_once(&"Death_A", 1.0)
		downed.emit()
	else:
		state = &"hit"
		_loop = &""
		_timer = minf(0.45, _play_once(&"Hit_A", 1.4))
	return true

func revive() -> void:
	vitals.hp = vitals.max_hp * REVIVE_FRACTION
	state = &"hit"
	_timer = minf(1.2, _play_once(&"Lie_StandUp", 1.2))
	revived.emit()
	Feel.number(global_position + Vector3(0, 2.1, 0), "BACK ON THEIR FEET", &"heal")

# ------------------------------------------------------------------ helpers
func _danger() -> Telegraph:
	for t in get_tree().get_nodes_in_group(&"telegraph"):
		if t.visible and t.is_inside_tree() and t.contains(global_position):
			return t
	return null

func _flee(t: Telegraph) -> void:
	var out := _flat(global_position - t.global_position)
	if t.shape == &"cone": # run sideways out of a breath cone
		var yaw := t.global_rotation.y
		var side := signf(angle_difference(yaw, atan2(out.x, out.z)))
		side = side if side != 0.0 else 1.0
		out = Vector3(sin(yaw + side * PI / 2.0), 0.0, cos(yaw + side * PI / 2.0))
	if out.length() < 0.01:
		out = Vector3(sin(face_yaw), 0.0, cos(face_yaw))
	_move(out.normalized(), FLEE_SPEED, true)

func _pick_target() -> Node3D:
	var best: Node3D = null
	var bd := 22.0
	for t in get_tree().get_nodes_in_group(&"hurtable"):
		if t.get(&"state") == &"dead" or (t.has_method(&"is_airborne") and t.is_airborne()):
			continue
		var d := _edge(t)
		if d < bd:
			bd = d
			best = t
	return best

func _most_hurt() -> Node3D:
	var best: Node3D = null
	var low := HEAL_BELOW
	for h in get_tree().get_nodes_in_group(&"hero"):
		if h.state == &"dead":
			continue
		var f: float = h.vitals.hp / h.vitals.max_hp
		if f < low:
			low = f
			best = h
	return best

func _follow(dt: float) -> void:
	if leader == null or not is_instance_valid(leader):
		return
	var y: float = leader.get(&"face_yaw") if leader.get(&"face_yaw") != null else 0.0
	var s: Vector2 = _cfg.slot
	var c := cos(y)
	var n := sin(y)
	var spot := leader.global_position + Vector3(-s.x * c + s.y * n, 0.0, s.x * n + s.y * c)
	var d := _flat(spot - global_position).length()
	if d > 0.6:
		_go_to(spot, 7.2 if d > 5.0 else (5.0 if d > 2.0 else 2.2), dt)

func _go_to(p: Vector3, speed: float, _dt: float) -> void:
	_move(_flat(p - global_position).normalized(), speed, true)

func _move(dir: Vector3, speed: float, face_move: bool) -> void:
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	if face_move and dir.length() > 0.01:
		face_yaw = lerp_angle(face_yaw, atan2(dir.x, dir.z), 0.25)

func _face(p: Vector3, rate: float, dt: float) -> void:
	face_yaw = lerp_angle(face_yaw, atan2(p.x - global_position.x, p.z - global_position.z), 1.0 - exp(-rate * dt))

func _edge(t: Node3D) -> float:
	var r: float = t.get(&"radius") if t.get(&"radius") != null else 0.5
	return _flat(t.global_position - global_position).length() - r

func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

func _play_loop(clip: StringName) -> void:
	if _loop != clip and _ap.has_animation(clip):
		_loop = clip
		_ap.play(clip, 0.2)

func _play_once(clip: StringName, speed: float) -> float:
	if not _ap.has_animation(clip):
		return 0.5
	_ap.play(clip, 0.1, speed)
	return _ap.get_animation(clip).length / speed

func _fit_height(height: float) -> void:
	var box := AABB()
	var first := true
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var b := (model.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if box.size.y > 0.0:
		model.scale = Vector3.ONE * (height / box.size.y)
