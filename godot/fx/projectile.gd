class_name Projectile
extends Node3D
## An arrow or a magic bolt that homes on its target and calls target.on_hit() when it arrives.

const LIFE := 2.5
var target: Node3D
var dmg := 10.0
var speed := 20.0
var shooter: Node3D
var _life := LIFE

static func shoot(parent: Node, from: Vector3, to: Node3D, damage: float, spd: float, by: Node3D, kind: StringName = &"arrow") -> Projectile:
	var p := Projectile.new()
	p.target = to
	p.dmg = damage
	p.speed = spd
	p.shooter = by
	var mi := MeshInstance3D.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if kind == &"bolt":
		var s := SphereMesh.new()
		s.radius = 0.16
		s.height = 0.32
		mi.mesh = s
		m.albedo_color = Color(0.75, 0.5, 1.8) # over 1: glows through the bloom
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
		queue_free()
