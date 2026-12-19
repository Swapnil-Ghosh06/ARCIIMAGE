class_name CamRig
extends Node3D
## Third-person camera: a SpringArm3D (so walls and pillars push it in) orbiting the player's head.
## Turns with the captured mouse, a Mac trackpad two-finger pan, wheel events (trackpad in the browser)
## and the arrow keys. With a lock target it turns to keep the target in view and pulls back when the
## target's body is close, so a huge enemy stays in frame.

const LENGTH := 9.5
const LENGTH_NEAR := 12.5
const PITCH_MIN := -0.15
const PITCH_MAX := 1.1

var player: Player
var yaw := 0.0
var pitch := 0.36
var sens := 1.0
var invert_y := false
var shake := 0.0

var arm: SpringArm3D
var cam: Camera3D

func _ready() -> void:
	top_level = true
	arm = SpringArm3D.new()
	arm.collision_mask = 1
	arm.margin = 0.3
	arm.spring_length = LENGTH
	var probe := SphereShape3D.new()
	probe.radius = 0.3
	arm.shape = probe
	add_child(arm)
	cam = Camera3D.new()
	cam.fov = 55.0
	cam.far = 600.0
	arm.add_child(cam)
	cam.current = true

func _unhandled_input(e: InputEvent) -> void:
	var inv := -1.0 if invert_y else 1.0
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_turn(-e.relative.x * 0.0024 * sens, e.relative.y * 0.0024 * sens * inv)
	elif e is InputEventPanGesture: # Mac trackpad, two fingers (desktop builds)
		_turn(-e.delta.x * 0.03 * sens, e.delta.y * 0.02 * sens * inv)
	elif e is InputEventMouseButton and e.pressed: # trackpad in the browser arrives as wheel steps
		var f: float = e.factor if e.factor > 0.0 else 1.0
		match e.button_index:
			MOUSE_BUTTON_WHEEL_LEFT: _turn(0.03 * f * sens, 0.0)
			MOUSE_BUTTON_WHEEL_RIGHT: _turn(-0.03 * f * sens, 0.0)
			MOUSE_BUTTON_WHEEL_UP: _turn(0.0, -0.02 * f * sens * inv)
			MOUSE_BUTTON_WHEEL_DOWN: _turn(0.0, 0.02 * f * sens * inv)

func _turn(dyaw: float, dpitch: float) -> void:
	yaw += dyaw
	pitch = clampf(pitch + dpitch, PITCH_MIN, PITCH_MAX)

func _process(dt: float) -> void:
	if player == null:
		return
	var keys := Input.get_vector(&"cam_left", &"cam_right", &"cam_down", &"cam_up")
	_turn(-keys.x * 2.4 * dt * sens, -keys.y * 1.4 * dt * sens)
	var near := 0.0
	var t := player.lock_target
	if t and is_instance_valid(t):
		var want := atan2(t.global_position.x - player.global_position.x, t.global_position.z - player.global_position.z)
		yaw = lerp_angle(yaw, want, 1.0 - exp(-5.5 * dt))
		pitch = lerpf(pitch, 0.24, 1.0 - exp(-2.3 * dt))
		near = clampf(1.0 - player._edge_dist(t) / 8.0, 0.0, 1.0)
	player.cam_yaw = yaw
	global_position = global_position.lerp(player.global_position + Vector3(0, 1.55, 0), 1.0 - exp(-14.0 * dt))
	arm.spring_length = lerpf(arm.spring_length, lerpf(LENGTH, LENGTH_NEAR, near), 1.0 - exp(-3.0 * dt))
	arm.rotation = Vector3(-pitch, yaw + PI, 0.0)
	# shake through the lens offsets: the spring arm owns cam.position and resets would fight it
	if shake > 0.001:
		cam.h_offset = (randf() - 0.5) * shake * 0.5
		cam.v_offset = (randf() - 0.5) * shake * 0.5
		shake *= pow(0.004, dt)
	else:
		cam.h_offset = 0.0
		cam.v_offset = 0.0
