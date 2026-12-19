class_name Main
extends Node3D
## Game flow for the arena slice: title -> fight -> fallen / victory -> retry.
## Builds the arena, the knight, Varekhal, the camera, HUD and screens, and wires game feel.

static var quick_restart := false # a retry skips the title
static var run_start_ms := 0 # for the victory screen: time and falls across retries
static var falls := 0
const SECTOR_EVERY := 0.8

@export var skip_title := false
var player: Player
var companions: Array[Companion] = []
var dragon: Dragon
var cam: CamRig
var hud: Hud
var screens: Screens
var state := &"title" # title | fight | paused | fallen | victory
var _attempt_open := false # one brain attempt per fight, closed exactly once
var _sector_t := 0.0

func _ready() -> void:
	get_viewport().size_changed.connect(_fit_render)
	_fit_render()
	process_mode = Node.PROCESS_MODE_ALWAYS # main handles Esc while paused; the world below pauses
	var arena: Node = load("res://world/arena.tscn").instantiate()
	arena.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(arena)
	player = load("res://actors/player.tscn").instantiate()
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(player)
	player.global_position = Vector3(0, 0, -18)
	for role in [&"brute", &"healer", &"ranger"]:
		var c: Companion = load("res://actors/companion.tscn").instantiate()
		c.role = role
		c.leader = player
		c.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(c)
		var slot: Vector2 = Companion.ROLES[role].slot
		c.global_position = player.global_position + Vector3(-slot.x, 0, slot.y)
		companions.append(c)
	dragon = load("res://actors/dragon.tscn").instantiate()
	add_child(dragon)
	dragon.global_position = Vector3(0, 0, 6)
	dragon.rotation.y = PI
	cam = CamRig.new()
	cam.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(cam)
	cam.player = player
	var edge := arena.find_child("Boundary") as CollisionObject3D
	if edge: # the invisible edge wall keeps bodies in; it must not shove the camera into the knight
		cam.arm.add_excluded_object(edge.get_rid())
	cam.global_position = player.global_position + Vector3(0, 1.55, 0)
	Feel.cam = cam
	Sfx.loop(&"ambient", true, self, -12.0)
	hud = Hud.new()
	add_child(hud)
	hud.bind(player, dragon, companions)
	screens = Screens.new()
	add_child(screens)
	screens.begin_pressed.connect(_begin)
	screens.resume_pressed.connect(func(): _pause(false))
	screens.retry_pressed.connect(_retry)
	screens.forget_pressed.connect(func(): Mind.forget(); screens.set_record(Mind.journal()))
	screens.settings_changed.connect(func(sens, inv): cam.sens = sens; cam.invert_y = inv)
	_wire_feel()
	player.died.connect(func():
		falls += 1
		_close_attempt(true)
		_end(&"fallen"))
	dragon.died.connect(func():
		_close_attempt(false)
		_end(&"victory"))
	player.rolled.connect(func(dir):
		if state == &"fight":
			Mind.observe_dodge(BrainViews.dodge_dir(dragon.global_position, player.global_position, dir)))
	if skip_title or quick_restart:
		quick_restart = false
		_begin()
	else:
		_set_state(&"title")

func _wire_feel() -> void:
	player.hit_landed.connect(func(_t, heavy):
		Feel.hitstop(0.11 if heavy else 0.06)
		Feel.shake(0.25 if heavy else 0.12))
	player.damaged.connect(func(a):
		Feel.number(player.global_position + Vector3(0, 2, 0), str(a), &"taken")
		Sfx.play(&"hit_heavy", player.global_position + Vector3(0, 1, 0), -2.0, 0.85)
		hud.hurt(a)
		Feel.shake(minf(0.6, a / 50.0)))
	player.dodged.connect(func(): Feel.number(player.global_position + Vector3(0, 2.1, 0), "DODGED", &"dodge"))
	player.healed.connect(func(a):
		Sfx.play(&"heal", player.global_position, -4.0)
		Feel.number(player.global_position + Vector3(0, 2, 0), "+%d" % a, &"heal"))
	dragon.damaged.connect(func(a, crit, at):
		Feel.number(at, str(a), &"crit" if crit else &"hit")
		Feel.sparks(at, Color(1, 0.55, 0.2) if crit else Color(1, 0.85, 0.6), 28 if crit else 16))
	dragon.slam.connect(func(k): Feel.shake(k))

func _begin() -> void:
	_attempt_open = true
	if run_start_ms == 0:
		run_start_ms = Time.get_ticks_msec()
	_set_state(&"fight")
	player.lock_target = dragon
	_capture()

func _set_state(s: StringName) -> void:
	state = s
	var fighting := s == &"fight"
	player.controllable = fighting
	dragon.process_mode = Node.PROCESS_MODE_PAUSABLE if s != &"title" else Node.PROCESS_MODE_DISABLED
	get_tree().paused = s == &"paused"
	hud.visible = fighting or s == &"paused"
	screens.show_screen(s)
	var j := Mind.journal()
	match s:
		&"title":
			screens.set_record(j)
		&"fallen":
			screens.show_journal(&"fallen", "Attempt %d. Varekhal remembers everything you just did." % j.attempts, j.lines)
		&"victory":
			var t := (Time.get_ticks_msec() - run_start_ms) / 1000
			screens.show_journal(&"victory", "Time %dm %ds · Falls %d · Varekhal's record vs you: %d–%d" % [t / 60, t % 60, falls, j.wins, j.attempts - j.wins], j.lines)
	if not fighting:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _pause(on: bool) -> void:
	if on and state == &"fight":
		_set_state(&"paused")
	elif not on and state == &"paused":
		_set_state(&"fight")
		_capture()

func _end(kind: StringName) -> void:
	await get_tree().create_timer(2.2 if kind == &"fallen" else 4.0).timeout
	if is_inside_tree():
		_set_state(kind)

func _close_attempt(dragon_won: bool) -> void:
	if _attempt_open:
		_attempt_open = false
		Mind.end_attempt(dragon_won)

func _retry() -> void:
	_close_attempt(true) # restarting mid-fight counts for the dragon; after a fall or a win it is closed already
	quick_restart = true
	get_tree().paused = false
	if get_tree().current_scene == self: # tests run main as a plain child
		get_tree().reload_current_scene()

func _process(dt: float) -> void:
	if state != &"fight":
		return
	_sector_t -= dt
	if _sector_t <= 0.0:
		_sector_t = SECTOR_EVERY
		Mind.observe_sector(BrainViews.sector(dragon.global_position, dragon.rotation.y, player.global_position))

## Capture the mouse for camera look; if the browser refuses, clicks and keys still work.
func _capture() -> void:
	if not skip_title and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed(&"pause"):
		_pause(state == &"fight")
	elif e.is_action_pressed(&"lock_on") and state == &"fight":
		player.lock_target = null if player.lock_target else dragon
	elif e is InputEventMouseButton and e.pressed and state == &"fight" and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_capture()
	elif e.is_action_pressed(&"confirm") and state == &"title":
		_begin()

func _notification(what: int) -> void:
	# Esc in the browser releases the pointer before the key event arrives: treat losing focus as pause
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and state == &"fight":
		_pause(true)

func _fit_render() -> void:
	var v := get_viewport()
	v.scaling_3d_scale = render_scale(v.size.x * v.size.y)

## 3D render scale for a canvas of `px` pixels: keeps Retina screens near 2.3 MP so the GPU keeps 60 fps.
static func render_scale(px: float) -> float:
	return clampf(sqrt(2.3e6 / px), 0.5, 1.0)
