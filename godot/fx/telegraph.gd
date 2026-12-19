class_name Telegraph
extends MeshInstance3D
## A circle, cone (facing local +Z) or ring drawn on the ground before an attack lands, plus the
## matching hit test, so what you see is exactly what can hit you.

var shape: StringName = &"circle"
var radius := 1.0
var inner := 0.0
var angle := TAU
var progress := 0.0:
	set(v):
		progress = v
		if material_override:
			material_override.set_shader_parameter(&"progress", v)

func _enter_tree() -> void:
	add_to_group(&"telegraph") # companions read these to know where not to stand

func setup(shape_name: StringName, r: float, cone_angle := 0.0, ring_inner := 0.0) -> void:
	shape = shape_name
	radius = r
	angle = cone_angle if shape_name == &"cone" else TAU
	inner = ring_inner if shape_name == &"ring" else 0.0
	var quad := PlaneMesh.new()
	quad.size = Vector2(2, 2)
	mesh = quad
	scale = Vector3(r, 1, r)
	var m := ShaderMaterial.new()
	m.shader = preload("res://fx/telegraph.gdshader")
	m.set_shader_parameter(&"half_angle", angle * 0.5)
	m.set_shader_parameter(&"inner", inner / r)
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	position.y = 0.06
	progress = 0.0

func _process(_dt: float) -> void:
	if material_override:
		material_override.set_shader_parameter(&"time", Time.get_ticks_msec() / 1000.0)

func contains(p: Vector3) -> bool:
	var d := Vector2(p.x - global_position.x, p.z - global_position.z)
	var dist := d.length()
	if dist > radius or dist < inner:
		return false
	if shape != &"cone":
		return true
	var yaw := global_rotation.y
	return absf(angle_difference(yaw, atan2(d.x, d.y))) <= angle * 0.5
