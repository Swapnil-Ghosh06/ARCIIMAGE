extends Node3D
## Game flow for the arena slice: title -> fight -> fallen / victory -> retry.
## Builds the arena, the knight, Varekhal, the camera, HUD and screens, and wires game feel.

static var quick_restart := false # a retry skips the title

@export var skip_title := false
var player: Player
var companions: Array[Companion] = []
var dragon: Dragon
var cam: CamRig
var hud: Hud
var screens: Screens
var state := &"title" # title | fight | paused | fallen | victory

func _ready() -> void:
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
	cam.global_position = player.global_position + Vector3(0, 1.55, 0)
	Feel.cam = cam
	hud = Hud.new()
	add_child(hud)
	hud.bind(player, dragon, companions)
	screens = Screens.new()
	add_child(screens)
	screens.begin_pressed.connect(_begin)
	screens.resume_pressed.connect(func(): _pause(false))
	screens.retry_pressed.connect(_retry)
	screens.settings_changed.connect(func(sens, inv): cam.sens = sens; cam.invert_y = inv)
	_wire_feel()
	player.died.connect(func(): _end(&"fallen"))
	dragon.died.connect(func(): _end(&"victory"))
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
		Feel.shake(minf(0.6, a / 50.0)))
	player.dodged.connect(func(): Feel.number(player.global_position + Vector3(0, 2.1, 0), "DODGED", &"dodge"))
	player.healed.connect(func(a): Feel.number(player.global_position + Vector3(0, 2, 0), "+%d" % a, &"heal"))
	dragon.damaged.connect(func(a, crit, at): Feel.number(at, str(a), &"crit" if crit else &"hit"))
	dragon.slam.connect(func(k): Feel.shake(k))

func _begin() -> void:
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

func _retry() -> void:
	quick_restart = true
	get_tree().paused = false
	get_tree().reload_current_scene()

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
