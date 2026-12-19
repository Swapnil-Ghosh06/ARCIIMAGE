extends RefCounted
## The squad: Barbarian (brute), Mage (healer), Rogue (ranger). They fight, heal, dodge and get revived.

var tree: SceneTree
var root: Node3D
var _saved_mind: Object

func cleanup() -> void:
	if _saved_mind:
		Mind.backend = _saved_mind
		_saved_mind = null
	if root:
		root.queue_free()
		await tree.process_frame

func _fake() -> FakeMind:
	_saved_mind = Mind.backend
	var f := FakeMind.new()
	f.next_decision = -1 # the dragon never attacks unless a test forces it
	Mind.backend = f
	return f

func _world(player_at := Vector3(0, 0, -14)) -> Array:
	root = Fixture.world(tree)
	var p := Fixture.player(root)
	p.global_position = player_at
	var d := Fixture.dragon(root, Vector3.ZERO)
	return [p, d]

func test_brute_closes_and_hits() -> void:
	_fake()
	var s := _world()
	var c := Fixture.companion(root, &"brute", Vector3(0, 0, -10), s[0])
	var hp0: int = s[1].hp
	await Fixture.frames(tree, 360)
	T.ok(s[1].hp < hp0, "the Barbarian walked in and hit the dragon")
	T.eq(c.ally_index, 1, "Barbarian is ally 1")

func test_ranger_projectile_hits() -> void:
	var f := _fake()
	var s := _world()
	var c := Fixture.companion(root, &"ranger", Vector3(0, 0, -12), s[0])
	var hp0: int = s[1].hp
	await Fixture.frames(tree, 240)
	T.ok(s[1].hp < hp0, "an arrow landed")
	T.ok(f.find(&"observe_damage").any(func(x): return x[1] == 3), "damage credited to ally 3")
	T.eq(c.ally_index, 3, "Rogue is ally 3")

func test_healer_heals_most_hurt() -> void:
	var f := _fake()
	var s := _world()
	var p: Player = s[0]
	var brute := Fixture.companion(root, &"brute", Vector3(3, 0, -14), p)
	var mage := Fixture.companion(root, &"healer", Vector3(-3, 0, -14), p)
	p.vitals.hp = 50.0
	brute.vitals.hp = 150.0
	await Fixture.frames(tree, 180)
	T.near(p.vitals.hp, 95.0, 0.01, "player healed by min(45, missing)")
	T.eq(f.find(&"observe_heal"), [[&"observe_heal", 2, 45.0]], "heal reported for ally 2")
	T.eq(mage.ally_index, 2, "Mage is ally 2")

func test_leaves_telegraph() -> void:
	_fake()
	var s := _world()
	var c := Fixture.companion(root, &"ranger", Vector3(10, 0, -10), s[0])
	await Fixture.frames(tree, 2)
	var t: Telegraph = load("res://fx/telegraph.tscn").instantiate()
	root.add_child(t)
	t.setup(&"circle", 4.0)
	t.global_position = Vector3(c.global_position.x, 0.06, c.global_position.z)
	await Fixture.frames(tree, int((0.2 + 1.0) * 60))
	T.ok(not t.contains(c.global_position), "out of the circle within reaction time + 1 s")

func test_downed_and_revived() -> void:
	_fake()
	var s := _world()
	var p: Player = s[0]
	var c := Fixture.companion(root, &"healer", p.global_position + Vector3(1.5, 0, 0), p)
	await Fixture.frames(tree, 2)
	c.receive_hit(999, s[1].global_position, 0.0, false)
	T.eq(c.state, &"dead", "downed at 0 hp")
	p.interact_held = true
	await Fixture.frames(tree, int(2.3 * 60))
	T.ok(c.state != &"dead", "back on their feet")
	T.near(c.vitals.hp, 0.45 * c.vitals.max_hp, 0.5, "revived at 45%")

func test_companion_receives_dragon_hit() -> void:
	_fake()
	var s := _world(Vector3(0, 0, -20))
	var c := Fixture.companion(root, &"brute", Vector3(0, 0, 6), s[0])
	await Fixture.frames(tree, 2)
	var d: Dragon = s[1]
	var hp0 := c.vitals.hp
	d.force_attack(Dragon.Kind.BITE)
	for i in 120:
		await tree.physics_frame
		if c.vitals.hp < hp0:
			break
	T.near(hp0 - c.vitals.hp, 30.0, 0.01, "bite hits a companion for 30")

func test_roll_emits_rolled() -> void:
	var s := _world()
	var p: Player = s[0]
	var dirs: Array = []
	p.rolled.connect(func(d): dirs.append(d))
	p.press(&"roll")
	await Fixture.frames(tree, 3)
	T.eq(dirs.size(), 1, "one roll signal")

func test_brute_ember_cleave() -> void:
	root = Fixture.world(tree)
	var d := Fixture.dragon(root, Vector3(0, 0, 5))
	d.set_physics_process(false)
	var c := Fixture.companion(root, &"brute", Vector3(0, 0, 0.6))
	c.cleave_cd = 0.0
	await Fixture.frames(tree, 120)
	T.ok(Sfx.played.get(&"slam", 0) > 0 and c.cleaves > 0, "the barbarian cast an ember cleave")
