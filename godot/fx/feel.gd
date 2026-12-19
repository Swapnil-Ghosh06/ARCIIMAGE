extends Node
## Game feel, shared by everything: hitstop (a brief freeze on impact), camera shake, floating numbers.

const COLORS := {
	&"hit": Color(1, 0.95, 0.85), &"crit": Color(1, 0.62, 0.2), &"taken": Color(1, 0.3, 0.25),
	&"heal": Color(0.45, 1, 0.55), &"dodge": Color(0.55, 0.8, 1),
}
var cam: CamRig
var _stop_until := 0

## Freeze the game for t real seconds (0.06 light hit, 0.11 heavy).
func hitstop(t: float) -> void:
	Engine.time_scale = 0.06
	_stop_until = maxi(_stop_until, Time.get_ticks_msec() + int(t * 1000.0))

func shake(k: float) -> void:
	if cam:
		cam.shake = maxf(cam.shake, k)

func number(pos: Vector3, text: String, kind: StringName) -> void:
	var scene := get_tree().current_scene if get_tree().current_scene else get_tree().root
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0011
	l.font_size = 44 if kind == &"crit" else 34
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.modulate = COLORS.get(kind, Color.WHITE)
	scene.add_child(l)
	l.global_position = pos + Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
	var tw := l.create_tween().set_ignore_time_scale(true)
	tw.set_parallel(true)
	tw.tween_property(l, "global_position", l.global_position + Vector3(0, 1.4, 0), 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.35)
	tw.chain().tween_callback(l.queue_free)

func _process(_dt: float) -> void:
	if _stop_until and Time.get_ticks_msec() >= _stop_until:
		_stop_until = 0
		Engine.time_scale = 1.0

func _scene() -> Node:
	return get_tree().current_scene if get_tree().current_scene else get_tree().root

## A one-shot burst of glowing sparks (hits) or embers.
func sparks(pos: Vector3, color: Color, amount := 18, speed := 7.0) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = 0.45
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.09, 0.09)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = color * 3.0
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = preload("res://fx/soft_dot.tres")
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = mat
	p.mesh = mesh
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 0.4, 0.1, 0))
	p.color_ramp = fade
	_scene().add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)

## A shockwave of dust rolling out along the ground (slams, landings).
func ring(pos: Vector3, radius: float, color := Color(0.85, 0.6, 0.4, 0.7)) -> void:
	var m := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.82
	t.outer_radius = 1.0
	t.rings = 48
	t.ring_segments = 6
	m.mesh = t
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = color
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scene().add_child(m)
	m.global_position = Vector3(pos.x, 0.15, pos.z)
	m.scale = Vector3(0.3, 0.25, 0.3)
	var tw := m.create_tween().set_parallel(true)
	tw.tween_property(m, "scale", Vector3(radius, 0.6, radius), 0.55).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.55).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(m.queue_free)
	sparks(pos + Vector3(0, 0.3, 0), Color(0.9, 0.55, 0.3), 26, 9.0)
