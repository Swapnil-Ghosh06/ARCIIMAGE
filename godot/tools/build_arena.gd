extends SceneTree
## Generates res://world/arena.tscn: run `godot --headless --path godot --script tools/build_arena.gd`.
## The result is an ordinary scene, so it can be opened and edited in the Godot editor afterwards.

const R := 25.0           # fighting radius
const WORLD_SCALE := 0.538 # KayKit units to metres (knight 1.85 m), same as the Three.js version
var arena: Node3D
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	rng.seed = 7
	arena = Node3D.new()
	arena.name = "Arena"
	_environment()
	_floor()
	_boundary()
	_ring()
	_braziers()
	_remains()
	_mountains()
	_embers()
	var packed := PackedScene.new()
	packed.pack(arena)
	var err := ResourceSaver.save(packed, "res://world/arena.tscn")
	print("saved arena.tscn: ", error_string(err))
	arena.free()
	quit(0 if err == OK else 1)

func _own(n: Node, parent: Node = null) -> Node:
	(parent if parent else arena).add_child(n)
	n.owner = arena
	return n

func _prop(file: String, pos: Vector3, s: float, yaw: float, tilt := 0.0, parent: Node = null) -> Node3D:
	var n: Node3D = load("res://assets/" + file).instantiate()
	n.position = pos
	n.rotation = Vector3(tilt, yaw, 0)
	n.scale = Vector3.ONE * WORLD_SCALE * s
	_own(n, parent)
	return n

func _group(name: String) -> Node3D:
	var g := Node3D.new()
	g.name = name
	return _own(g)

func _entrance(a: float) -> bool: # leave the gap you came in through (toward -Z)
	return absf(angle_difference(a, -PI / 2)) < 0.35

func _environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.012, 0.014, 0.035)
	sm.sky_horizon_color = Color(0.36, 0.1, 0.05)
	sm.ground_horizon_color = Color(0.2, 0.06, 0.04)
	sm.ground_bottom_color = Color(0.02, 0.015, 0.015)
	sm.sky_curve = 0.12
	sm.sun_angle_max = 8.0
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 0.9
	env.fog_enabled = true
	env.fog_light_color = Color(0.11, 0.055, 0.045)
	env.fog_density = 0.016
	env.fog_sky_affect = 0.35
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 0.9
	var we := WorldEnvironment.new()
	we.name = "Environment"
	we.environment = env
	_own(we)
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color(0.72, 0.77, 1.0)
	moon.light_energy = 0.9
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 70.0
	moon.rotation = Vector3(deg_to_rad(-48), deg_to_rad(-140), 0)
	_own(moon)
	var lava := OmniLight3D.new()
	lava.name = "LavaGlow"
	lava.light_color = Color(1, 0.35, 0.1)
	lava.light_energy = 2.2
	lava.omni_range = 34.0
	lava.omni_attenuation = 1.4
	lava.position = Vector3(0, 3, 0)
	_own(lava)

func _floor() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	_own(body)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	cs.shape = box
	cs.position.y = -0.5
	_own(cs, body)
	var outer := MeshInstance3D.new()
	outer.name = "Wastes"
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	outer.mesh = plane
	var om := StandardMaterial3D.new()
	om.albedo_color = Color(0.06, 0.048, 0.045)
	om.roughness = 1.0
	outer.material_override = om
	outer.position.y = -0.02
	_own(outer, body)
	var lair := MeshInstance3D.new()
	lair.name = "LavaFloor"
	var disc := CylinderMesh.new()
	disc.top_radius = R + 3.0
	disc.bottom_radius = R + 3.0
	disc.height = 0.1
	disc.radial_segments = 96
	lair.mesh = disc
	var mat := ShaderMaterial.new()
	mat.shader = load("res://world/lava.gdshader")
	for p in [["rock_noise", FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.02], ["crack_noise", FastNoiseLite.TYPE_CELLULAR, 0.012]]:
		var nt := NoiseTexture2D.new()
		var fn := FastNoiseLite.new()
		fn.noise_type = p[1]
		fn.frequency = p[2]
		fn.seed = rng.randi()
		if p[1] == FastNoiseLite.TYPE_CELLULAR:
			fn.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
		nt.noise = fn
		nt.seamless = true
		nt.width = 512
		nt.height = 512
		mat.set_shader_parameter(p[0], nt)
	lair.material_override = mat
	lair.position.y = 0.0
	_own(lair, body)

## An invisible wall around the fighting area (36 boxes), with the gate gap closed behind you.
func _boundary() -> void:
	var wall := StaticBody3D.new()
	wall.name = "Boundary"
	_own(wall)
	for i in 36:
		var a := TAU * i / 36.0
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(4.6, 6, 1)
		cs.shape = b
		cs.position = Vector3(cos(a) * (R + 0.5), 3, sin(a) * (R + 0.5))
		cs.rotation.y = -a + PI / 2
		_own(cs, wall)

func _ring() -> void:
	var g := _group("Ruins")
	for i in 18:
		var a := TAU * i / 18.0 + 0.2
		if _entrance(a):
			continue
		var p := Vector3(cos(a) * (R + 2), 0, sin(a) * (R + 2))
		if i % 3 == 0:
			_prop("rubble_large.glb", p, 2.2, rng.randf() * TAU, 0.0, g)
		else:
			_prop("pillar.glb", p, 2.6, rng.randf() * 0.3, 0.12 if i % 5 == 0 else 0.0, g)
		if i % 4 == 1:
			_prop("banner_thin_red.glb", p * 0.98, 2.4, -a + PI / 2, 0.0, g)
	var wall_w := 4.0 * WORLD_SCALE * 1.6
	var a := 0.0
	while a < TAU:
		if not _entrance(a):
			_prop("wall_cracked.glb", Vector3(cos(a) * (R + 6), 0, sin(a) * (R + 6)), 1.6, -a + PI / 2, rng.randf_range(-0.05, 0.05), g)
		a += wall_w / (R + 6)

func _braziers() -> void:
	var g := _group("Braziers")
	var lit := 0
	for i in 8:
		var a := TAU * i / 8.0 + 0.6
		if _entrance(a):
			continue
		var p := Vector3(cos(a) * (R - 0.5), 0, sin(a) * (R - 0.5))
		_prop("barrier_column.glb", p, 0.6, -a, 0.0, g)
		_prop("candle_triple.glb", p + Vector3(0, 0.45, 0), 3.0, 0.0, 0.0, g)
		var flame := _flame(p + Vector3(0, 1.9, 0))
		_own(flame, g)
		if lit < 4 and i % 2 == 0: # a few real lights; the rest glow through emission and bloom
			var l := OmniLight3D.new()
			l.light_color = Color(1, 0.55, 0.2)
			l.light_energy = 2.5
			l.omni_range = 11.0
			l.position = p + Vector3(0, 2.4, 0)
			_own(l, g)
			lit += 1

func _flame(p: Vector3) -> GPUParticles3D:
	var f := GPUParticles3D.new()
	f.name = "Flame"
	f.position = p
	f.amount = 24
	f.lifetime = 0.8
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 12.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.2
	pm.gravity = Vector3(0, 0.6, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.2
	var curve := CurveTexture.new()
	var c := Curve.new()
	c.add_point(Vector2(0, 1))
	c.add_point(Vector2(1, 0))
	curve.curve = c
	pm.scale_curve = curve
	f.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.7, 0.7)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(1, 0.55, 0.2, 0.85)
	m.albedo_texture = preload("res://fx/soft_dot.tres") # soft sprite, not a hard square
	q.material = m
	f.draw_pass_1 = q
	return f

func _remains() -> void:
	var g := _group("Remains")
	for i in 45:
		var a := rng.randf() * TAU
		var d := rng.randf_range(5, 23)
		var f: String = ["skull.gltf", "bone_A.gltf", "ribcage.gltf", "skull.gltf", "bone_A.gltf"][rng.randi() % 5]
		_prop(f, Vector3(cos(a) * d, 0, sin(a) * d), rng.randf_range(0.45, 0.95), rng.randf() * TAU, rng.randf_range(-0.25, 0.25), g)
	_prop("ribcage.gltf", Vector3(-14, 0, 10), 7.0, 0.6, 0.0, g)
	_prop("ribcage.gltf", Vector3(16, 0, -6), 6.0, 2.2, 0.0, g)
	_prop("skull.gltf", Vector3(6, 0, 17), 5.0, 3.6, 0.0, g)
	# the giant remains block movement
	var body := StaticBody3D.new()
	body.name = "RemainsCollision"
	_own(body, g)
	for spec in [[Vector3(-14, 0, 10), 2.5], [Vector3(16, 0, -6), 2.2], [Vector3(6, 0, 17), 2.0]]:
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = spec[1]
		cyl.height = 4.0
		cs.shape = cyl
		cs.position = spec[0] + Vector3(0, 2, 0)
		_own(cs, body)

func _mountains() -> void:
	var g := _group("Mountains")
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.035, 0.025, 0.03)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.disable_fog = true # silhouettes against the ember sky
	for i in 34:
		var a := TAU * i / 34.0 + rng.randf() * 0.1
		var d := rng.randf_range(150, 210)
		var mi := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = rng.randf_range(0.0, 3.0)
		cone.bottom_radius = rng.randf_range(30, 60)
		cone.height = rng.randf_range(30, 75)
		cone.radial_segments = 7
		cone.rings = 1
		mi.mesh = cone
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(cos(a) * d, cone.height * 0.5 - 6.0, sin(a) * d)
		mi.rotation.y = rng.randf() * TAU
		mi.scale.x = rng.randf_range(1.1, 1.9)
		_own(mi, g)

func _embers() -> void:
	var e := GPUParticles3D.new()
	e.name = "Embers"
	e.amount = 260
	e.lifetime = 6.0
	e.position = Vector3(0, 0.3, 0)
	e.visibility_aabb = AABB(Vector3(-30, -1, -30), Vector3(60, 20, 60))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(R, 0.2, R)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 25.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.4
	pm.gravity = Vector3(0, 0.1, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	e.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.08, 0.08)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 0.5, 0.15, 0.9)
	m.albedo_texture = preload("res://fx/soft_dot.tres")
	q.material = m
	e.draw_pass_1 = q
	_own(e)
