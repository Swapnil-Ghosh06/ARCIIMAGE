class_name Projectile
extends Node3D
## An arrow or a magic bolt that homes on its target and calls target.on_hit() when it arrives.

const LIFE := 2.5
var target: Node3D
var dmg := 10.0
var speed := 20.0
var shooter: Node3D
var kind: StringName = &"arrow"
var _life := LIFE

static func shoot(parent: Node, from: Vector3, to: Node3D, damage: float, spd: float, by: Node3D, kind: StringName = &"arrow") -> Projectile:
	var p := Projectile.new()
	p.target = to
	p.dmg = damage
	p.speed = spd
	p.shooter = by
	p.kind = kind
	var mi := MeshInstance3D.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var glow := {&"bolt": Color(0.6, 0.4, 1.0), &"ember": Color(1.0, 0.45, 0.1), &"hex": Color(0.5, 1.0, 0.6)}
	if kind in glow:
		var s := SphereMesh.new()
		s.radius = 0.32 if kind == &"ember" else 0.18
		s.height = s.radius * 2.0
		mi.mesh = s
		m.albedo_color = glow[kind] * 2.2 # over 1: glows through the bloom
		var l := OmniLight3D.new()
		l.light_color = glow[kind]
		l.light_energy = 3.0 if kind == &"ember" else 1.6
		l.omni_range = 5.0
		p.add_child(l)
		p.add_child(_trail(glow[kind], s.radius))
	else:
		var b := BoxMesh.new()
		b.size = Vector3(0.04, 0.04, 0.7)
		mi.mesh = b
		m.albedo_color = Color(1.6, 1.3, 0.8)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	parent.add_child(p)
	p.global_position = from
	return p

func _physics_process(dt: float) -> void:
	_life -= dt
	if _life <= 0.0 or not is_instance_valid(target):
		queue_free()
		return
	var big: bool = target.get(&"radius") != null and target.radius > 2.0
	var aim := target.global_position + Vector3(0, 2.5 if big else 1.1, 0)
	var to := aim - global_position
	var dist := to.length()
	if dist > 0.001:
		look_at(aim, Vector3.UP)
	global_position += to.normalized() * minf(dist, speed * dt)
	if dist < (2.2 if big else 0.6):
		if target.get(&"state") != &"dead":
			target.on_hit(roundi(dmg * randf_range(0.9, 1.1)), shooter)
		if kind == &"ember":
			Feel.ring(global_position, 3.0, Color(1, 0.5, 0.15, 0.8))
			Sfx.play(&"slam", global_position, -6.0, 1.6)
		elif kind != &"arrow":
			Feel.sparks(global_position, (m_color()), 16, 5.0)
		queue_free()

func m_color() -> Color:
	return Color(0.6, 0.4, 1.0) if kind == &"bolt" else Color(0.5, 1.0, 0.6)

## Soft glowing motes shed behind a magic shot.
static func _trail(c: Color, r: float) -> CPUParticles3D:
	var t := CPUParticles3D.new()
	t.amount = 40
	t.lifetime = 0.45
	t.local_coords = false
	t.direction = Vector3.ZERO
	t.spread = 180.0
	t.initial_velocity_min = 0.2
	t.initial_velocity_max = 0.8
	t.gravity = Vector3(0, 0.6, 0)
	t.scale_amount_min = 0.6
	t.scale_amount_max = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(r * 2.2, r * 2.2)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = preload("res://fx/soft_dot.tres")
	q.material = mat
	t.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(c.r, c.g, c.b, 0.9))
	g.set_color(1, Color(c.r, c.g, c.b, 0.0))
	t.color_ramp = g
	return t
