extends RefCounted
## Player combat behaviour in a small physics world.

var tree: SceneTree
var root: Node3D

func cleanup() -> void:
	if root:
		root.queue_free()
		await tree.process_frame

func _setup(dummy_at := Vector3(0, 0, 1.5)) -> Array:
	root = Fixture.world(tree)
	var p := Fixture.player(root)
	var d := Fixture.dummy(root, dummy_at)
	await Fixture.frames(tree, 2)
	return [p, d]

func test_light_hits_dummy_once() -> void:
	var s := await _setup()
	var p: Player = s[0]
	var d = s[1]
	p.press(&"attack_light")
	await Fixture.frames(tree, 40)
	T.eq(d.hits.size(), 1, "exactly one hit")
	if d.hits.size() == 1:
		T.ok(d.hits[0] >= 19 and d.hits[0] <= 27, "damage 22 ±10%% (got %d)" % d.hits[0])

func test_combo_chains_on_queued_clicks() -> void:
	var s := await _setup()
	var p: Player = s[0]
	var d = s[1]
	for i in 3:
		p.press(&"attack_light")
		await Fixture.frames(tree, 6)
	await Fixture.frames(tree, 90)
	T.eq(d.hits.size(), 3, "three queued clicks give three hits")
	var want := [22, 24, 36]
	for i in mini(3, d.hits.size()):
		T.near(d.hits[i], want[i], want[i] * 0.1 + 0.5, "hit %d damage" % (i + 1))

func test_roll_after_swing_within_buffer() -> void:
	var s := await _setup()
	var p: Player = s[0]
	p.press(&"attack_light")
	await Fixture.frames(tree, 5)
	p.press(&"roll")
	var rolled_at := -1
	for f in range(5, 30):
		await tree.physics_frame
		if p.state == &"roll":
			rolled_at = f
			break
	T.ok(rolled_at > 0, "a buffered roll comes out as soon as the swing allows it")

func test_stale_roll_is_dropped() -> void:
	var s := await _setup()
	var p: Player = s[0]
	p.press(&"attack_heavy") # the whirlwind allows a roll only after ~1.2 s
	await Fixture.frames(tree, 2)
	p.press(&"roll")
	var rolled := false
	for f in 160:
		await tree.physics_frame
		rolled = rolled or p.state == &"roll"
	T.ok(not rolled, "a roll pressed long before it could happen never fires late")

func test_refused_when_empty() -> void:
	var s := await _setup()
	var p: Player = s[0]
	var refused := [0]
	p.stamina_refused.connect(func(): refused[0] += 1)
	p.vitals.stamina = 0.0
	p.press(&"attack_light")
	await Fixture.frames(tree, 3)
	T.eq(refused[0], 1, "refusal is signalled")
	T.eq(p.state, &"free", "state stays free")

func test_guard_front_only() -> void:
	var s := await _setup(Vector3(20, 0, 20))
	var p: Player = s[0]
	p.guard_held = true
	await Fixture.frames(tree, 3)
	T.eq(p.state, &"guard", "holding guard guards")
	var hp0 := p.vitals.hp
	p.receive_hit(50, p.global_position + Vector3(0, 0, 3), 0.0, false) # in front (+Z)
	T.near(hp0 - p.vitals.hp, 10.0, 0.6, "front hit takes 20%")
	hp0 = p.vitals.hp
	p.vitals.iframes = 0.0
	p.receive_hit(50, p.global_position + Vector3(0, 0, -3), 0.0, false) # from behind
	T.near(hp0 - p.vitals.hp, 50.0, 0.6, "hit from behind takes full damage")

func test_movement_has_weight() -> void:
	var s := await _setup(Vector3(0, 0, 30))
	var p: Player = s[0]
	p.move_input = Vector2(0, 1)
	await tree.physics_frame
	await tree.physics_frame
	var early := Vector2(p.velocity.x, p.velocity.z).length()
	T.ok(early > 0.0 and early < Player.WALK * 0.8, "ramps up instead of snapping (%.2f)" % early)
	await Fixture.frames(tree, 30)
	T.ok(Vector2(p.velocity.x, p.velocity.z).length() > Player.WALK * 0.95, "reaches walking speed")
	p.move_input = Vector2.ZERO
	await tree.physics_frame
	T.ok(Vector2(p.velocity.x, p.velocity.z).length() > 0.5, "slides a little when stopping")

func test_ember_lance_hits_and_cools_down() -> void:
	root = Fixture.world(tree)
	var p := Fixture.player(root)
	var d := Fixture.dragon(root, Vector3(0, 0, 9))
	d.set_physics_process(false) # a still target
	await Fixture.frames(tree, 2)
	var hp0 := d.hp
	p.press(&"spell")
	await Fixture.frames(tree, 90)
	T.ok(hp0 - d.hp >= Player.SPELL.dmg * 0.9, "the lance landed (%d damage)" % (hp0 - d.hp))
	T.ok(p.spell_cd > 0.0, "the spell is cooling down")
	var hp1 := d.hp
	p.press(&"spell")
	await Fixture.frames(tree, 60)
	T.eq(d.hp, hp1, "no second cast during the cooldown")
