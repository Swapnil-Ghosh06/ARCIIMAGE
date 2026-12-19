extends RefCounted
## Sound for every combat event, and the look pass: gear, head scale, hit flash.

var tree: SceneTree
var root: Node3D

func cleanup() -> void:
	if root:
		root.queue_free()
		await tree.process_frame

func test_sfx_every_event_has_a_stream() -> void:
	for e in Sfx.EVENTS:
		T.ok(Sfx.stream(e) != null, "stream for %s" % e)

func test_hit_on_dragon_plays_hit() -> void:
	root = Fixture.world(tree)
	var p := Fixture.player(root)
	var d := Fixture.dragon(root, Vector3(0, 0, 10))
	await Fixture.frames(tree, 2)
	var n0: int = Sfx.played.get(&"hit", 0)
	d.on_hit(20, p)
	T.eq(Sfx.played.get(&"hit", 0), n0 + 1, "a hit sound per hit")

func test_companions_carry_their_weapons() -> void:
	root = Fixture.world(tree)
	var c := Fixture.companion(root, &"healer", Vector3.ZERO)
	var r := Fixture.companion(root, &"ranger", Vector3(3, 0, 0))
	await Fixture.frames(tree, 1)
	T.ok(c.model.find_child("2H_Staff", true, false) != null, "the mage holds a staff")
	T.ok(r.model.find_child("1H_Crossbow", true, false) != null, "the rogue holds a crossbow")
	T.ok(c.model.find_child("Head", true, false) != null, "adult head from the base body")

func test_hit_flash_is_brief_and_subtle() -> void:
	root = Fixture.world(tree)
	var p := Fixture.player(root)
	var d := Fixture.dragon(root, Vector3(0, 0, 10))
	await Fixture.frames(tree, 2)
	d.on_hit(20, p)
	Engine.time_scale = 0.06 # hitstop must not stretch the flash
	await tree.process_frame
	await tree.process_frame
	var peak := 0.0
	for m in d._mats:
		peak = maxf(peak, m[0].emission.v * m[0].emission_energy_multiplier - m[1].v * m[2])
	T.ok(peak > 0.0 and peak < 0.5, "flash adds a little light, not a glow (%.2f)" % peak)
	var until := Time.get_ticks_msec() + 250 # the flash runs on real time; engine timers can outpace it headless
	while Time.get_ticks_msec() < until:
		await tree.process_frame
	await tree.process_frame
	Engine.time_scale = 1.0
	T.eq(d._mats[0][0].emission, d._mats[0][1], "flash gone after 0.25 s real time")

func test_render_scale_caps_pixels() -> void:
	T.eq(Main.render_scale(1280 * 720), 1.0, "small screens render at full size")
	var s: float = Main.render_scale(3420 * 2000)
	T.ok(s >= 0.5 and 3420 * 2000 * s * s <= 2.4e6, "retina renders about 2.3 MP (%.2f)" % s)

## Untextured particle quads render as hard squares; every particle must draw a soft sprite.
func test_particles_are_soft_sprites() -> void:
	var bare: Array[String] = []
	for path in ["res://world/arena.tscn", "res://actors/dragon.tscn"]:
		var n: Node = load(path).instantiate()
		for p in n.find_children("*", "GPUParticles3D", true, false):
			var mat: StandardMaterial3D = p.draw_pass_1.material if p.draw_pass_1.material else p.material_override
			if mat == null or mat.albedo_texture == null:
				bare.append("%s:%s" % [path.get_file(), p.name])
		n.free()
	root = Fixture.world(tree)
	Feel.sparks(Vector3.ZERO, Color.WHITE)
	for p in tree.current_scene.find_children("*", "CPUParticles3D", true, false) if tree.current_scene else tree.root.find_children("*", "CPUParticles3D", true, false):
		if p.mesh.material.albedo_texture == null:
			bare.append("sparks")
	T.eq(bare, [] as Array[String], "particles with no soft texture")
