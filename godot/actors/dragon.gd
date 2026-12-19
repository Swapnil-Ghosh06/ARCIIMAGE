class_name Dragon
extends CharacterBody3D
## Varekhal. Stalks into sword range, telegraphs an attack on the ground, strikes, then stays low and
## open for a moment (the recover window) before the next one. Every choice comes from the brain (Mind):
## which attack, at whom, aimed where. It reports each hit, the damage it takes and a reward per attack.

signal hp_changed(hp: int, max_hp: int)
signal attack_named(name: String)
signal damaged(amount: int, crit: bool, at: Vector3)
signal died
signal slam(strength: float) # camera shake hook

enum Kind { BITE, FIRE, DIVE, TAIL, GUST }
const NAMES := ["Bite", "Fire breath", "Dive", "Tail sweep", "Wing gust"]
const MAX_HP := 3200
const HEIGHT := 15.0
const HOVER := 0.0 # it stalks on the ground; it only takes off to dive or gust
const STALK_SPEED := 3.2
const IDLE_WAIT := [1.5, 1.0, 0.8]
const RECOVER := [1.5, 1.1, 0.8]
const SPEED_MULT := [1.0, 0.88, 0.75]
const BITE := { radius = 3.4, windup = 0.95, dmg = 30, knock = 5.0, follow = 0.9 }
const FIRE := { range = 17.0, angle = 0.95, windup = 1.15, breath = 1.8, tick_dmg = 7, ticks_per_s = 6.0, after = 0.7 }
const DIVE := { rise = 1.0, height = 17.0, radius = 6.0, track = 1.8, lock = 1.3, slam_at = 0.3, dmg = 38, knock = 8.0, end = 1.6 }
const TAIL := { radius = 8.5, inner = 1.5, windup = 0.85, spin = 0.6, hit_at = 0.25, dmg = 26, knock = 7.0, after = 0.9 }
const GUST := { radius = 9.0, windup = 0.8, rise = 2.5, dmg = 12, knock = 12.0, after = 1.0 }
const ARENA_LIMIT := 21.0 # the dive stays this close to the arena centre
const AIRBORNE_Y := 4.5

var radius := 3.6
var hp := MAX_HP
var phase := 1
var state: StringName = &"idle"
var atk := {}
var _t := 0.0
var _stagger_at := 0.8
var _tele: Telegraph
var _ap: AnimationPlayer
var pose: DragonPose
var _forced := -1
var _head: Node3D
var _hurt_shapes: Array[CollisionShape3D] = []
var _airborne := false
var _mats: Array = [] # [material, base emission, base energy] for the hit flash
var _flash_end := 0 # real-time ms, so hitstop does not stretch the flash
const FLASH_MS := 120.0

@onready var rig: Node3D = $Rig
@onready var model: Node3D = $Rig/Model
@onready var eye_light: OmniLight3D = $EyeLight
@onready var fire: GPUParticles3D = $Fire

func _ready() -> void:
	_fit_model()
	_recolor()
	_ap = model.find_children("*", "AnimationPlayer", true, false)[0]
	for c in [&"Idle Stand", &"Walk", &"Run", &"Fly", &"Idle Sit"]:
		if _ap.has_animation(c):
			_ap.get_animation(c).loop_mode = Animation.LOOP_LINEAR
	_ap.play(&"Idle Stand")
	pose = DragonPose.new()
	model.find_children("*", "Skeleton3D", true, false)[0].add_child(pose)
	_attach_hurtboxes()
	for cs in $Hurtbox.find_children("*", "CollisionShape3D", true, false):
		_hurt_shapes.append(cs)

func _clip(short: StringName) -> StringName:
	return short if _ap.has_animation(short) else &""

func _anim(short: StringName, speed := 1.0, blend := 0.2) -> void:
	var c := _clip(short)
	if c:
		_ap.play(c, blend, speed)

# ------------------------------------------------------------------ damage
func on_hit(dmg: int, from: Node3D) -> void:
	if state == &"dead" or is_airborne():
		return
	var mult := 1.5 if state == &"stagger" else (1.2 if state == &"recover" else 1.0)
	var d := roundi(dmg * mult)
	hp = maxi(0, hp - d)
	if atk:
		atk.taken = atk.get("taken", 0) + d
	var ally = from.get(&"ally_index") if from else null
	Mind.observe_damage(ally if ally != null else 0, d)
	var at := global_position.lerp(from.global_position, 0.6) + Vector3(0, 2.2, 0) if from else global_position + Vector3(0, 3, 0)
	damaged.emit(d, mult > 1.0, at)
	Sfx.play(&"hit_heavy" if mult > 1.0 else &"hit", at)
	_flash_end = Time.get_ticks_msec() + int(FLASH_MS)
	hp_changed.emit(hp, MAX_HP)
	var frac := float(hp) / MAX_HP
	if hp <= 0:
		_die()
	elif frac < 0.66 and phase == 1:
		_enrage(2)
	elif frac < 0.33 and phase == 2:
		_enrage(3)
	elif frac < _stagger_at and state != &"stagger":
		_stagger_at -= 0.2
		_end_attack()
		_enter(&"stagger")
		_anim(&"Idle Sit", 0.6, 0.3)

func _enrage(p: int) -> void:
	phase = p
	_end_attack()
	_enter(&"roar")
	Sfx.play(&"roar", global_position, 4.0)
	_anim(&"Idle Stand", 0.8)
	slam.emit(0.9)

func _die() -> void:
	_end_attack()
	_enter(&"dead")
	_anim(&"Idle Sit", 0.4, 0.5)
	Sfx.play(&"roar", global_position, 4.0, 0.7)
	slam.emit(1.0)
	died.emit()

# ------------------------------------------------------------------ attacks
func force_attack(kind: int) -> void:
	_forced = kind
	_t = 99.0
	if state != &"idle":
		_end_attack()
		_enter(&"idle")

## Ask the brain: attack kind, target ally and aim. A forced attack (tests, scripted moments) skips it.
func choose_attack() -> Dictionary:
	var heroes := get_tree().get_nodes_in_group(&"hero")
	var kind := _forced
	var target: Node3D = null
	var aim := 0
	if kind >= 0:
		_forced = -1
	else:
		var r := Mind.decide(BrainViews.views(self, heroes))
		if r < 0:
			return {}
		kind = (r & 15) % Kind.size()
		aim = ((r >> 8) & 15) % 3
		var want := (r >> 4) & 15
		for h in heroes:
			if h.ally_index == want and h.state != &"dead":
				target = h
	if target == null:
		target = _nearest_hero()
	if target == null:
		return {}
	return { kind = kind, target = target, aim = aim, dealt = 0, taken = 0, kills = 0, hit = {} }

static func attack_reward(dealt: float, kills: int, taken: float) -> float:
	return clampf(dealt / 40.0 + kills * 0.6 - taken / 80.0, -1.0, 1.0)

func is_airborne() -> bool:
	return rig.position.y > AIRBORNE_Y

func _begin_attack(a: Dictionary) -> void:
	atk = a
	attack_named.emit(NAMES[a.kind])
	Sfx.play(&"whoosh" if a.kind == Kind.DIVE else &"growl", global_position, 2.0)
	_tele = preload("res://fx/telegraph.tscn").instantiate()
	get_parent().add_child(_tele)
	match a.kind:
		Kind.BITE:
			a.spot = a.target.global_position
			_tele.setup(&"circle", BITE.radius)
			_tele.global_position = Vector3(a.spot.x, 0.06, a.spot.z)
		Kind.FIRE:
			_tele.setup(&"cone", FIRE.range, FIRE.angle)
			_tele.global_position = Vector3(global_position.x, 0.06, global_position.z)
			_tele.rotation.y = rotation.y
		Kind.DIVE:
			_tele.setup(&"circle", DIVE.radius)
			_tele.global_position = _clamp_arena(Vector3(a.target.global_position.x, 0.06, a.target.global_position.z))
			_tele.visible = false
			slam.emit(0.2)
		Kind.TAIL:
			_tele.setup(&"ring", TAIL.radius, 0.0, TAIL.inner)
			_tele.global_position = Vector3(global_position.x, 0.06, global_position.z)
		Kind.GUST:
			_tele.setup(&"circle", GUST.radius)
			_tele.global_position = Vector3(global_position.x, 0.06, global_position.z)
	_enter(&"telegraph")

func _end_attack() -> void:
	if atk:
		Mind.reward(attack_reward(atk.dealt, atk.kills, atk.taken))
	if _tele:
		_tele.queue_free()
		_tele = null
	fire.emitting = false
	Sfx.loop(&"fire", false, self)
	atk = {}

## Hit every hero inside the telegraph; once per attack unless `multi`.
func _strike(dmg: int, knock: float, multi := false, unblockable := false) -> void:
	for h in get_tree().get_nodes_in_group(&"hero"):
		if not _tele.contains(h.global_position):
			continue
		if not multi and atk.hit.has(h):
			continue
		atk.hit[h] = true
		var before: float = h.vitals.hp
		if h.receive_hit(dmg, global_position, knock, unblockable):
			atk.dealt += before - h.vitals.hp
			if before > 0.0 and h.vitals.hp <= 0.0:
				atk.kills += 1
			Mind.note_hit(atk.kind)

# ------------------------------------------------------------------ loop
func _physics_process(dt: float) -> void:
	_t += dt
	velocity = Vector3.ZERO
	var fast: float = SPEED_MULT[phase - 1]
	var hover := HOVER + sin(Time.get_ticks_msec() / 600.0) * 0.35
	match state:
		&"idle":
			var target := _nearest_hero()
			if target:
				var to := target.global_position - global_position
				to.y = 0.0
				var d := to.length()
				var sp := clampf((d - (radius + 2.0)) / 3.0, -0.4, 1.0) * STALK_SPEED
				if d > 0.1:
					velocity = to / d * sp + Vector3(-to.z, 0, to.x) / d * 0.5
				_turn_toward(target.global_position, 2.5, dt)
				var in_range := d - radius < 4.0
				if _t > IDLE_WAIT[phase - 1] and (in_range or _t > 4.0 or _forced >= 0):
					var a := choose_attack()
					if a:
						_begin_attack(a)
			rig.position.y = lerpf(rig.position.y, hover, dt * 3.0)
		&"telegraph":
			_run_windup(dt, fast)
		&"attack":
			_run_attack(dt)
		&"recover":
			rig.position.y = lerpf(rig.position.y, 0.3, dt * 5.0)
			if _t >= RECOVER[phase - 1] - 1e-4:
				_back_to_idle()
		&"stagger":
			rig.position.y = lerpf(rig.position.y, 0.4, dt * 4.0)
			if _t > 2.6:
				_back_to_idle()
		&"roar":
			if _t > 2.2:
				_back_to_idle()
		&"dead":
			rig.position.y = lerpf(rig.position.y, -0.6, dt * 1.5)
	_drive_look()
	move_and_slide()
	if is_airborne() != _airborne: # nothing can reach it up there: disable every hurtbox
		_airborne = is_airborne()
		for cs in _hurt_shapes:
			cs.set_deferred(&"disabled", _airborne)
	eye_light.light_energy = 3.0 + (4.0 if atk else 0.0)

func _run_windup(dt: float, fast: float) -> void:
	match atk.kind:
		Kind.DIVE:
			_dive_windup(dt, fast)
			return
		Kind.TAIL:
			_tele.progress = _t / (TAIL.windup * fast)
			rig.position.y = lerpf(rig.position.y, 0.5, dt * 5.0)
			if _tele.progress >= 1.0:
				_anim(&"Walk", 2.2, 0.1)
				_enter(&"attack")
			return
		Kind.GUST:
			_tele.progress = _t / (GUST.windup * fast)
			rig.position.y = lerpf(rig.position.y, HOVER + GUST.rise, dt * 3.0)
			if _tele.progress >= 1.0:
				_anim(&"Fly", 1.6, 0.1)
				_strike(GUST.dmg, GUST.knock)
				Sfx.play(&"whoosh", global_position, 4.0, 0.8)
				Feel.ring(global_position, GUST.radius, Color(0.7, 0.75, 0.8, 0.5))
				slam.emit(0.5)
				_free_tele()
				_enter(&"attack")
			return
	if atk.kind == Kind.BITE:
		var k: float = _t / (BITE.windup * fast)
		_tele.progress = k
		_turn_toward(atk.spot, 5.0, dt)
		if k >= 0.55:
			if not atk.get("lunged", false):
				atk.lunged = true
				_anim(&"Run", 1.5, 0.1)
			var to: Vector3 = atk.spot - global_position
			to.y = 0.0
			if to.length() > 3.5:
				velocity = to.normalized() * 18.0
		rig.position.y = lerpf(rig.position.y, 0.6, dt * 6.0)
		if k >= 1.0:
			_strike(BITE.dmg, BITE.knock)
			Sfx.play(&"slam", atk.spot, -4.0, 1.5)
			Feel.ring(atk.spot, BITE.radius)
			slam.emit(0.45)
			_enter(&"attack")
	else:
		var aim_yaw: float = _yaw_to(atk.target.global_position) + [0.0, 0.32, -0.32][atk.aim]
		_turn_to_yaw(aim_yaw, 3.0, dt)
		var k: float = _t / (FIRE.windup * fast)
		_tele.progress = k
		_tele.global_position = Vector3(global_position.x, 0.06, global_position.z)
		_tele.rotation.y = rotation.y
		rig.position.y = lerpf(rig.position.y, HOVER + 1.2, dt * 3.0)
		if k >= 1.0:
			_anim(&"Idle Stand", 0.7)
			fire.emitting = true
			Sfx.loop(&"fire", true, self, 2.0)
			_enter(&"attack")

func _run_attack(dt: float) -> void:
	match atk.kind:
		Kind.DIVE:
			var spot: Vector3 = atk.spot
			rig.position.y = lerpf(rig.position.y, 0.2, minf(1.0, dt * 14.0))
			velocity = Vector3(spot.x - global_position.x, 0.0, spot.z - global_position.z) * 10.0
			if _t > DIVE.slam_at and not atk.get("slammed", false):
				atk.slammed = true
				_strike(DIVE.dmg, DIVE.knock, false, true)
				Sfx.play(&"slam", global_position, 6.0)
				Feel.ring(global_position, DIVE.radius * 1.3)
				slam.emit(1.0)
				_free_tele()
			if _t > DIVE.end:
				_to_recover()
			return
		Kind.TAIL:
			if _t <= TAIL.spin:
				rotation.y += dt * TAU / TAIL.spin
				if _t > TAIL.hit_at and not atk.get("swept", false):
					atk.swept = true
					_strike(TAIL.dmg, TAIL.knock)
					Sfx.play(&"whoosh", global_position, 3.0, 1.3)
					slam.emit(0.5)
			else:
				_free_tele()
				if _t > TAIL.spin + TAIL.after:
					_to_recover()
			return
		Kind.GUST:
			if _t > GUST.after:
				_to_recover()
			return
	if atk.kind == Kind.BITE:
		if _t > BITE.follow:
			_to_recover()
		return
	if _t <= FIRE.breath:
		rotation.y += sin(_t * 2.2) * 0.35 * dt # the breath sweeps, so standing still is never safe
		_tele.global_position = Vector3(global_position.x, 0.06, global_position.z)
		_tele.rotation.y = rotation.y
		_tele.progress = 1.0
		var tick := int(_t * FIRE.ticks_per_s)
		if tick != atk.get("tick", -1):
			atk.tick = tick
			_strike(FIRE.tick_dmg, 0.0, true)
	else:
		fire.emitting = false
		Sfx.loop(&"fire", false, self)
		if _tele:
			_tele.queue_free()
			_tele = null
		if _t > FIRE.breath + FIRE.after:
			_to_recover()

## Rise out of reach, then a shadow (the telegraph) tracks the target and locks just before the slam.
func _dive_windup(dt: float, fast: float) -> void:
	if _t < DIVE.rise:
		rig.position.y = lerpf(rig.position.y, DIVE.height, dt * 2.5)
		return
	var k: float = _t - DIVE.rise
	_tele.visible = true
	if k < DIVE.lock * fast:
		var tp: Vector3 = atk.target.global_position
		_tele.global_position = _tele.global_position.lerp(_clamp_arena(Vector3(tp.x, 0.06, tp.z)), minf(1.0, dt * 5.0))
	_tele.progress = k / (DIVE.track * fast)
	var to := Vector3(_tele.global_position.x - global_position.x, 0.0, _tele.global_position.z - global_position.z)
	velocity = to * 2.0
	_turn_toward(_tele.global_position, 3.0, dt)
	if k >= DIVE.track * fast:
		atk.spot = Vector3(_tele.global_position.x, global_position.y, _tele.global_position.z)
		_anim(&"Fly", 1.8, 0.15)
		_enter(&"attack")

func _clamp_arena(p: Vector3) -> Vector3:
	var flat := Vector2(p.x, p.z)
	if flat.length() > ARENA_LIMIT:
		flat = flat.normalized() * ARENA_LIMIT
	return Vector3(flat.x, p.y, flat.y)

func _free_tele() -> void:
	if _tele:
		_tele.queue_free()
		_tele = null

func _to_recover() -> void:
	_end_attack()
	_enter(&"recover")

func _back_to_idle() -> void:
	_enter(&"idle")
	_anim(&"Idle Stand", 1.0, 0.3)

func _enter(s: StringName) -> void:
	state = s
	_t = 0.0

# ------------------------------------------------------------------ look
## Picks the body clip from what the dragon is doing, and sets jaw and neck so each attack reads.
func _drive_look() -> void:
	var jaw := 0.0
	var pitch := 0.0
	var k: float = _tele.progress if _tele else 0.0
	match state:
		&"idle":
			var want := &"Fly" if rig.position.y > 2.0 else (&"Walk" if velocity.length() > 0.6 else &"Idle Stand")
			if _ap.current_animation != want:
				_anim(want, 1.0, 0.3)
		&"telegraph", &"attack":
			match atk.get("kind", -1):
				Kind.BITE:
					jaw = 0.0 if state == &"attack" else k
					pitch = 0.35 * k
				Kind.FIRE:
					jaw = 1.0 if state == &"attack" else 0.4 * k
					pitch = 0.25 if state == &"attack" else -0.5 * k # rear up, then pour it down
				Kind.GUST:
					jaw = 0.6 * k
					pitch = -0.3
				Kind.TAIL:
					pitch = 0.2
		&"roar":
			jaw = 1.0
			pitch = -0.7
		&"stagger":
			pitch = 0.5
			jaw = 0.3
		&"dead":
			pitch = 0.6
	pose.jaw = jaw
	pose.neck_pitch = pitch

# ------------------------------------------------------------------ helpers
func _nearest_hero() -> Node3D:
	var best: Node3D = null
	var bd := INF
	for h in get_tree().get_nodes_in_group(&"hero"):
		if h.state == &"dead":
			continue
		var d := global_position.distance_to(h.global_position)
		if d < bd:
			bd = d
			best = h
	return best

func _yaw_to(p: Vector3) -> float:
	return atan2(p.x - global_position.x, p.z - global_position.z)

func _turn_toward(p: Vector3, rate: float, dt: float) -> void:
	_turn_to_yaw(_yaw_to(p), rate, dt)

func _turn_to_yaw(y: float, rate: float, dt: float) -> void:
	var d := angle_difference(rotation.y, y)
	rotation.y += signf(d) * minf(absf(d), rate * dt)

func _fit_model() -> void:
	var box := AABB()
	var first := true
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (rig.global_transform.affine_inverse() * mi.global_transform) * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	if box.size.y > 0.0:
		model.scale *= HEIGHT / box.size.y

## Ashen hide over the artist's hand-painted texture, ember eyes. Every surface gets emission so a hit can flash it.
func _recolor() -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(s) as StandardMaterial3D
			var mat: StandardMaterial3D = src.duplicate() if src else StandardMaterial3D.new()
			var name := src.resource_name if src else ""
			var base := Color.BLACK
			var energy := 1.0
			if name == "Material.001": # eyes
				mat.albedo_color = Color(1, 0.45, 0.1)
				base = Color(1, 0.35, 0.05)
				energy = 5.0
			elif name == "Low_Poly_Bake": # hide
				mat.albedo_color = Color(0.62, 0.52, 0.48)
				mat.roughness = 0.75
				mat.rim_enabled = true
				mat.rim = 0.35
				mat.rim_tint = 0.7
			mat.emission_enabled = true
			mat.emission = base
			mat.emission_energy_multiplier = energy
			_mats.append([mat, base, energy])
			m.set_surface_override_material(s, mat)

## Hurtboxes that follow the animation: head and tail ride bone attachments; the body capsule is in the scene.
func _attach_hurtboxes() -> void:
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var undo := 1.0 / sk.global_transform.basis.get_scale().x # attachments inherit the model scale; radii stay in metres
	for spec in [[&"Head", "DEF-neck.004_", 1.6], [&"Tail2", "DEF-tail.004_", 1.3], [&"Tail4", "DEF-tail.009_", 1.0]]:
		var bi := DragonPose.bone(sk, spec[1])
		if bi < 0:
			continue
		var att := BoneAttachment3D.new()
		att.bone_name = sk.get_bone_name(bi)
		sk.add_child(att)
		var area := Area3D.new()
		area.collision_layer = 4
		area.collision_mask = 0
		area.monitoring = false
		area.scale = Vector3.ONE * undo
		var cs := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = spec[2]
		cs.shape = sphere
		area.add_child(cs)
		att.add_child(area)
		_hurt_shapes.append(cs)
		if spec[0] == &"Head":
			_head = att

func _process(_dt: float) -> void:
	if _flash_end:
		var f := clampf((_flash_end - Time.get_ticks_msec()) / FLASH_MS, 0.0, 1.0)
		if f == 0.0:
			_flash_end = 0
		for m in _mats: # a faint ember pulse; a strong one flattens the dark scales into a toy
			m[0].emission = m[1].lerp(Color(1, 0.6, 0.35), f * 0.18)
			m[0].emission_energy_multiplier = m[2] + f * 0.4
	if _head == null:
		return
	# fire and the eye glow follow the head; the breath points along the dragon's facing, angled down
	fire.global_position = _head.global_position
	fire.global_rotation = Vector3(0.35, rotation.y, 0.0)
	eye_light.global_position = _head.global_position
