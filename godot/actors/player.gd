class_name Player
extends CharacterBody3D
## The knight. Reads intent (move_input, guard_held, sprint_held, buffered presses) and turns it into
## movement, attacks, rolls and flasks. Device input fills the intent fields unless use_device_input is off
## (tests drive the fields directly).

signal damaged(amount: int)
signal died
signal stamina_refused
signal dodged
signal hit_landed(target: Node3D, heavy: bool)
signal healed(amount: int)
signal rolled(dir: Vector3)

const WALK := 5.0
const SPRINT := 7.6
const GUARD_SPEED := 1.9
const LUNGE := 3.2
const LUNGE_STOP := 1.4
const ROLL_SPEED := 7.5
const SPRINT_DRAIN := 14.0
const FLASK_HEAL := 60
const ACCEL := 34.0 # m/s^2 speeding up; full walk in ~0.15 s, so the knight has weight
const BRAKE := 20.0 # m/s^2 slowing down: a short slide when stopping
## Ember Lance: a homing orb of fire from the knight's hand.
const SPELL := { dmg = 46, stam = 22.0, cd = 7.0, fire_at = 0.42, speed = 22.0, range = 30.0 }
const REVIVE_TIME := 2.2
const REVIVE_RANGE := 2.4
const HURTBOX_MASK := 4 # layer 3: enemy hurtboxes
const LOOPS := [&"Idle", &"Walking_A", &"Running_A", &"Running_B", &"Walking_Backwards", &"Running_Strafe_Left", &"Running_Strafe_Right", &"Blocking"]

@export var use_device_input := true
var vitals := Vitals.new(160.0)
var ally_index := 0 # brain order: 0 you, 1 Barbarian, 2 Mage, 3 Rogue
var state: StringName = &"free"
var lock_target: Node3D
var cam_yaw := 0.0
var move_input := Vector2.ZERO
var guard_held := false
var sprint_held := false
var interact_held := false
var revive_progress := 0.0 # 0..1 while holding E over a downed companion
var flasks := 3
var face_yaw := 0.0
var controllable := true
var spell_cd := 0.0

var _buf := InputBuffer.new()
var _swing := Swing.new()
var _t := 0.0
var _state_t := 0.0
var _dur := 0.0
var _combo := 0
var _queued := 0
var _combo_window := 0.0
var _knock := Vector3.ZERO
var _roll_dir := Vector3.ZERO
var _healed := false
var _slot := 0
var _ap: AnimationPlayer
var _spin_shape := SphereShape3D.new()
var _move := Vector2.ZERO # locomotion velocity, eased toward the wish
var _cast_done := false

@onready var model: Node3D = $Model
@onready var hitbox: Area3D = $Hitbox
@onready var anim_tree: AnimationTree = $AnimationTree

func _ready() -> void:
	_spin_shape.radius = 3.0
	_fit_model(1.85)
	_ap = model.find_children("*", "AnimationPlayer", true)[0]
	_build_anim_tree()

func press(action: StringName) -> void:
	_buf.press(action, _t)

# ------------------------------------------------------------------ per frame
func _physics_process(dt: float) -> void:
	_t += dt
	_state_t += dt
	_combo_window -= dt
	spell_cd = maxf(0.0, spell_cd - dt)
	if use_device_input:
		_read_device()
	vitals.tick(dt, state == &"guard")
	if state != &"dead":
		if controllable:
			_choose_action()
		_run_state(dt)
	velocity += _knock
	_knock *= pow(0.02, dt)
	velocity.y = -2.0 if is_on_floor() else velocity.y - 20.0 * dt
	move_and_slide()
	model.rotation.y = face_yaw
	hitbox.rotation.y = face_yaw

func _read_device() -> void:
	move_input = Input.get_vector(&"move_left", &"move_right", &"move_back", &"move_forward")
	guard_held = Input.is_action_pressed(&"guard")
	sprint_held = Input.is_action_pressed(&"sprint")
	interact_held = Input.is_action_pressed(&"interact")
	for a in [&"attack_light", &"attack_heavy", &"roll", &"flask", &"spell"]:
		if Input.is_action_just_pressed(a):
			press(a)

## Decide what a buffered press turns into this frame.
func _choose_action() -> void:
	var in_light_combo: bool = state == &"attack" and _swing.attack in Attacks.LIGHT
	# a click anywhere in a combo swing queues the next hit, so fast clicking always chains
	if in_light_combo and _buf.consume(&"attack_light", _t):
		_queued = mini(_queued + 1, Attacks.LIGHT.size() - _combo)
	var can_act: bool = state == &"free" or state == &"guard"
	var can_cancel: bool = state == &"attack" and _progress() >= float(_swing.attack.hit_at) + Swing.ACTIVE
	if not (can_act or can_cancel):
		return
	if _buf.consume(&"roll", _t):
		_start_roll()
	elif can_cancel and _queued > 0 and _combo < Attacks.LIGHT.size():
		_queued -= 1
		_start_attack(Attacks.LIGHT[_combo])
		_combo += 1
	elif _buf.consume(&"attack_heavy", _t):
		_combo = 0
		_queued = 0
		_start_attack(Attacks.HEAVY)
	elif _buf.consume(&"attack_light", _t):
		if _combo_window <= 0.0 or _combo >= Attacks.LIGHT.size():
			_combo = 0
		_queued = 0
		if _start_attack(Attacks.LIGHT[_combo]):
			_combo += 1
	elif can_act and _buf.consume(&"spell", _t):
		_start_spell()
	elif can_act and _buf.consume(&"flask", _t):
		_start_flask()

func _run_state(dt: float) -> void:
	var wish := _wish()
	match state:
		&"free":
			if interact_held and downed_near():
				_enter(&"revive")
				_act(&"Interact", 1.0)
				return
			if guard_held:
				_enter(&"guard")
				return
			var sprint := sprint_held and wish.length() > 0.3 and vitals.stamina > 2.0
			if sprint:
				vitals.stamina -= SPRINT_DRAIN * dt
				vitals.try_spend(0.0) # keeps the regen delay running while sprinting
			_locomote(wish, SPRINT if sprint else WALK, dt, null if sprint else lock_target)
		&"guard":
			if not guard_held:
				_enter(&"free")
				return
			_locomote(wish, GUARD_SPEED, dt, lock_target)
		&"attack":
			var k := _progress()
			velocity.x = 0.0
			velocity.z = 0.0
			if k < _swing.attack.hit_at:
				if lock_target:
					_face_toward(lock_target.global_position, 8.0, dt)
				if not (lock_target and _edge_dist(lock_target) < LUNGE_STOP):
					var f := _forward()
					velocity.x = f.x * LUNGE
					velocity.z = f.z * LUNGE
			hitbox.monitoring = _swing.is_active(k)
			if hitbox.monitoring:
				_hit_query()
			if k >= 1.0:
				_enter(&"free")
				_combo_window = 0.55
				_queued = 0
				if _combo >= Attacks.LIGHT.size():
					_combo = 0
		&"roll":
			var k := _state_t / _dur
			var sp := ROLL_SPEED * maxf(0.0, 1.0 - k * 1.1)
			velocity.x = _roll_dir.x * sp
			velocity.z = _roll_dir.z * sp
			if k >= 1.0:
				_enter(&"free")
		&"spell":
			velocity.x = 0.0
			velocity.z = 0.0
			var t := _spell_target()
			if t:
				_face_toward(t.global_position, 10.0, dt)
			if not _cast_done and _state_t >= _dur * SPELL.fire_at:
				_cast_done = true
				var hand := global_position + _forward() * 0.7 + Vector3(0, 1.4, 0)
				Sfx.play(&"bolt", hand, 0.0, 0.7)
				Feel.sparks(hand, Color(1, 0.5, 0.15), 14, 4.0)
				if t:
					Projectile.shoot(get_parent(), hand, t, SPELL.dmg, SPELL.speed, self, &"ember")
			if _state_t >= _dur:
				_enter(&"free")
		&"flask":
			if not _healed and _state_t >= _dur * 0.45:
				_healed = true
				var before := vitals.hp
				vitals.hp = minf(vitals.max_hp, vitals.hp + FLASK_HEAL)
				healed.emit(roundi(vitals.hp - before))
			_locomote(wish, 1.2, dt, lock_target, true)
			if _state_t >= _dur:
				_enter(&"free")
		&"revive":
			velocity.x = 0.0
			velocity.z = 0.0
			var c := downed_near()
			if not interact_held or c == null:
				revive_progress = 0.0
				_enter(&"free")
				return
			revive_progress += dt / REVIVE_TIME
			if revive_progress >= 1.0:
				revive_progress = 0.0
				c.revive()
				_enter(&"free")
		&"hit":
			velocity.x = 0.0
			velocity.z = 0.0
			if _state_t >= _dur:
				_enter(&"free")
	anim_tree.set("parameters/guard/blend_amount", move_toward(anim_tree.get("parameters/guard/blend_amount"), 1.0 if state == &"guard" else 0.0, dt * 8.0))

# ------------------------------------------------------------------ actions
func _start_attack(atk: Dictionary) -> bool:
	if not vitals.try_spend(atk.stam):
		stamina_refused.emit()
		return false
	if lock_target:
		face_yaw = _yaw_to(lock_target.global_position)
	elif _wish().length() > 0.2:
		var w := _wish()
		face_yaw = atan2(w.x, w.z)
	_swing.begin(atk)
	Sfx.play(&"swing_heavy" if atk.heavy else &"swing", global_position + Vector3(0, 1, 0), -3.0)
	_dur = _act(atk.clip, atk.speed)
	_enter(&"attack")
	return true

func _start_roll() -> void:
	if not vitals.start_roll():
		stamina_refused.emit()
		return
	var w := _wish()
	_roll_dir = w.normalized() if w.length() > 0.2 else -_forward()
	var clip := &"Dodge_Forward"
	var rel := angle_difference(face_yaw, atan2(_roll_dir.x, _roll_dir.z))
	if lock_target or w.length() <= 0.2:
		if absf(rel) > 2.3:
			clip = &"Dodge_Backward"
		elif absf(rel) > 0.8:
			clip = &"Dodge_Left" if rel > 0.0 else &"Dodge_Right"
	else:
		face_yaw = atan2(_roll_dir.x, _roll_dir.z)
	_dur = minf(0.62, _act(clip, 1.35, 0.05))
	rolled.emit(_roll_dir)
	Sfx.play(&"roll", global_position, -4.0)
	_queued = 0
	_combo = 0
	_enter(&"roll")

func _start_spell() -> void:
	if spell_cd > 0.0 or not vitals.try_spend(SPELL.stam):
		stamina_refused.emit()
		return
	spell_cd = SPELL.cd
	_cast_done = false
	_queued = 0
	_combo = 0
	_dur = _act(&"Spellcast_Shoot", 1.3)
	_enter(&"spell")

## Who the lance flies at: the lock target, else the nearest enemy in range.
func _spell_target() -> Node3D:
	if lock_target and is_instance_valid(lock_target):
		return lock_target
	var best: Node3D = null
	var bd: float = SPELL.range
	for h in get_tree().get_nodes_in_group(&"hurtable"):
		var d := global_position.distance_to(h.global_position)
		if d < bd and h.get(&"state") != &"dead":
			best = h
			bd = d
	return best

func _start_flask() -> void:
	if flasks <= 0:
		stamina_refused.emit()
		return
	flasks -= 1
	_healed = false
	_dur = _act(&"Use_Item", 1.3)
	_enter(&"flask")

## Damage from an enemy. Returns true if it connected (not rolled through).
func receive_hit(dmg: int, from: Vector3, knock: float, unblockable: bool) -> bool:
	if state == &"dead":
		return false
	if vitals.iframes > 0.0:
		dodged.emit()
		return false
	var to_src := from - global_position
	to_src.y = 0.0
	var front := to_src.length() < 0.01 or absf(angle_difference(face_yaw, atan2(to_src.x, to_src.z))) < 1.4
	var amount := float(dmg)
	var guarded := false
	if state == &"guard" and front and not unblockable:
		vitals.stamina -= dmg * 1.6
		if vitals.stamina > 0.0:
			amount *= 0.2
			guarded = true
			Sfx.play(&"block", global_position + Vector3(0, 1.2, 0))
			_act(&"Block_Hit", 1.4)
		else:
			vitals.stamina = 0.0 # guard broken: full damage and a long stagger below
	var applied := vitals.take(amount)
	if knock > 0.0 and to_src.length() > 0.01:
		_knock = -to_src.normalized() * knock
	damaged.emit(applied)
	if vitals.hp <= 0.0:
		_die()
	elif not guarded:
		_queued = 0
		_dur = 1.0 if state == &"guard" else minf(0.5, _act(&"Hit_A", 1.4))
		if state == &"guard":
			_act(&"Hit_B", 0.8)
		_enter(&"hit")
	return true

func _die() -> void:
	_enter(&"dead")
	velocity = Vector3.ZERO
	anim_tree.active = false
	_ap.play(&"Death_A", 0.15)
	died.emit()

## A downed companion close enough to revive, or null.
func downed_near() -> Node3D:
	for h in get_tree().get_nodes_in_group(&"hero"):
		if h != self and h.state == &"dead" and h.has_method(&"revive") and h.global_position.distance_to(global_position) < REVIVE_RANGE:
			return h
	return null

# ------------------------------------------------------------------ helpers
func _enter(s: StringName) -> void:
	state = s
	_move = Vector2(velocity.x - _knock.x, velocity.z - _knock.z) # carry momentum into the next state
	_state_t = 0.0
	hitbox.monitoring = false

func _progress() -> float:
	return _state_t / _dur if _dur > 0.0 else 1.0

func _forward() -> Vector3:
	return Vector3(sin(face_yaw), 0.0, cos(face_yaw))

## Input direction in world space, relative to the camera yaw. Length <= 1.
func _wish() -> Vector3:
	var y := cam_yaw
	return Vector3(sin(y) * move_input.y - cos(y) * move_input.x, 0.0, cos(y) * move_input.y + sin(y) * move_input.x)

func _locomote(wish: Vector3, speed: float, dt: float, lock: Node3D, quiet := false) -> void:
	var want := Vector2(wish.x, wish.z) * speed
	_move = _move.move_toward(want, (ACCEL if want.length() > _move.length() else BRAKE) * dt)
	var v := Vector3(_move.x, 0.0, _move.y)
	velocity.x = v.x
	velocity.z = v.z
	if lock:
		_face_toward(lock.global_position, 10.0, dt)
	elif wish.length() > 0.05:
		face_yaw = lerp_angle(face_yaw, atan2(wish.x, wish.z), 1.0 - exp(-12.0 * dt))
	if quiet:
		return
	var fwd := _forward()
	var right := Vector3(-cos(face_yaw), 0.0, sin(face_yaw))
	var target := Vector2(v.dot(right), v.dot(fwd)) / WALK
	var cur: Vector2 = anim_tree.get("parameters/loco/blend_position")
	anim_tree.set("parameters/loco/blend_position", cur.lerp(target, 1.0 - exp(-10.0 * dt)))

func _face_toward(p: Vector3, rate: float, dt: float) -> void:
	face_yaw = lerp_angle(face_yaw, _yaw_to(p), 1.0 - exp(-rate * dt))

func _yaw_to(p: Vector3) -> float:
	return atan2(p.x - global_position.x, p.z - global_position.z)

func _edge_dist(t: Node3D) -> float:
	var r: float = t.get(&"radius") if t.get(&"radius") != null else 0.5
	return Vector2(t.global_position.x - global_position.x, t.global_position.z - global_position.z).length() - r

## Engine shape query with the sword's hitbox (or a full circle for the whirlwind).
func _hit_query() -> void:
	var q := PhysicsShapeQueryParameters3D.new()
	var cs: CollisionShape3D = hitbox.get_child(0)
	if _swing.attack.arc >= TAU:
		q.shape = _spin_shape
		q.transform = Transform3D(Basis(), global_position + Vector3(0, 1, 0))
	else:
		q.shape = cs.shape
		q.transform = cs.global_transform
	q.collide_with_areas = true
	q.collide_with_bodies = false
	q.collision_mask = HURTBOX_MASK
	for r in get_world_3d().direct_space_state.intersect_shape(q, 16):
		var target := _hurtable_of(r.collider)
		if target and _swing.register_hit(target.get_instance_id()):
			target.on_hit(roundi(_swing.attack.dmg * randf_range(0.9, 1.1)), self)
			hit_landed.emit(target, _swing.attack.heavy)

func _hurtable_of(n: Node) -> Node3D:
	while n and not n.is_in_group(&"hurtable"):
		n = n.get_parent()
	return n as Node3D

func _fit_model(height: float) -> void:
	var box := AABB()
	var first := true
	for mi in model.find_children("*", "MeshInstance3D", true):
		var m := mi as MeshInstance3D
		var b := (model.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if box.size.y > 0.0:
		model.scale = Vector3.ONE * (height / box.size.y)

# ------------------------------------------------------------------ animation
## Locomotion blend space, a guard blend, and two one-shot slots that alternate so a new action
## crossfades over the previous one instead of snapping.
func _build_anim_tree() -> void:
	for n in LOOPS:
		if _ap.has_animation(n):
			_ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	var bt := AnimationNodeBlendTree.new()
	var loco := AnimationNodeBlendSpace2D.new()
	loco.min_space = Vector2(-1.2, -1.2)
	loco.max_space = Vector2(1.2, 1.6)
	for p in [[&"Idle", Vector2.ZERO], [&"Walking_A", Vector2(0, 0.45)], [&"Running_A", Vector2(0, 1)], [&"Running_B", Vector2(0, 1.5)],
			[&"Walking_Backwards", Vector2(0, -0.8)], [&"Running_Strafe_Left", Vector2(-1, 0)], [&"Running_Strafe_Right", Vector2(1, 0)]]:
		var an := AnimationNodeAnimation.new()
		an.animation = p[0]
		loco.add_blend_point(an, p[1], -1, StringName(p[0]))
	bt.add_node(&"loco", loco)
	var guard_anim := AnimationNodeAnimation.new()
	guard_anim.animation = &"Blocking"
	bt.add_node(&"guard_anim", guard_anim)
	bt.add_node(&"guard", AnimationNodeBlend2.new())
	bt.connect_node(&"guard", 0, &"loco")
	bt.connect_node(&"guard", 1, &"guard_anim")
	var prev := &"guard"
	for i in 2:
		var act := AnimationNodeAnimation.new()
		act.animation = &"Idle"
		bt.add_node(&"act%d" % i, act)
		bt.add_node(&"speed%d" % i, AnimationNodeTimeScale.new())
		var shot := AnimationNodeOneShot.new()
		shot.fadein_time = 0.08
		shot.fadeout_time = 0.18
		bt.add_node(&"shot%d" % i, shot)
		bt.connect_node(&"speed%d" % i, 0, &"act%d" % i)
		bt.connect_node(&"shot%d" % i, 0, prev)
		bt.connect_node(&"shot%d" % i, 1, &"speed%d" % i)
		prev = &"shot%d" % i
	bt.connect_node(&"output", 0, prev)
	anim_tree.tree_root = bt
	anim_tree.anim_player = anim_tree.get_path_to(_ap)
	anim_tree.active = true

## Play a one-shot clip at `speed`; returns its duration in seconds.
func _act(clip: StringName, speed := 1.0, fade := 0.08) -> float:
	if not _ap.has_animation(clip):
		push_warning("missing clip %s" % clip)
		return 0.3
	_slot = 1 - _slot
	var bt: AnimationNodeBlendTree = anim_tree.tree_root
	(bt.get_node(&"act%d" % _slot) as AnimationNodeAnimation).animation = clip
	(bt.get_node(&"shot%d" % _slot) as AnimationNodeOneShot).fadein_time = fade
	anim_tree.set("parameters/speed%d/scale" % _slot, speed)
	anim_tree.set("parameters/shot%d/request" % _slot, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	anim_tree.set("parameters/shot%d/request" % (1 - _slot), AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)
	return _ap.get_animation(clip).length / speed
