extends RefCounted
## Telegraph shapes and the dragon's fight loop.

var tree: SceneTree
var root: Node3D

func cleanup() -> void:
	if root:
		root.queue_free()
		await tree.process_frame

func _tele(shape: StringName, radius: float, angle := 0.0) -> Telegraph:
	root = Fixture.world(tree)
	var t: Telegraph = load("res://fx/telegraph.tscn").instantiate()
	root.add_child(t)
	t.setup(shape, radius, angle)
	return t

func test_cone_contains() -> void:
	var t := _tele(&"cone", 17.0, 0.95)
	T.ok(t.contains(Vector3(0, 0, 10)), "straight ahead is inside")
	T.ok(not t.contains(Vector3(0, 0, -2)), "behind is outside")
	T.ok(not t.contains(Vector3(9, 0, 5)), "wide to the side is outside")

func test_circle_contains() -> void:
	var t := _tele(&"circle", 3.4)
	T.ok(t.contains(Vector3(3.3, 0, 0)), "3.3 m is inside")
	T.ok(not t.contains(Vector3(3.5, 0, 0)), "3.5 m is outside")

func _fight(player_at: Vector3) -> Array:
	root = Fixture.world(tree)
	var p := Fixture.player(root)
	p.global_position = player_at
	var d := Fixture.dragon(root, Vector3.ZERO)
	await Fixture.frames(tree, 2)
	return [p, d]

func test_attack_then_recover_then_idle() -> void:
	var s := await _fight(Vector3(0, 0, 6))
	var d: Dragon = s[1]
	d.force_attack(0)
	var seen: Array[StringName] = []
	var recover_frames := 0
	for f in 400:
		await tree.physics_frame
		if seen.is_empty() or seen[-1] != d.state:
			seen.append(d.state)
		if d.state == &"recover":
			recover_frames += 1
		if d.state == &"idle" and seen.has(&"recover"):
			break
	T.eq(seen.slice(0, 4), [&"telegraph", &"attack", &"recover", &"idle"] as Array[StringName], "fight loop order")
	T.near(recover_frames, 90, 1.5, "recover lasts 1.5 s in phase 1")

func test_recover_multiplier() -> void:
	var s := await _fight(Vector3(0, 0, 30))
	var d: Dragon = s[1]
	d.state = &"recover"
	var hp0 := d.hp
	d.on_hit(100, s[0])
	T.eq(hp0 - d.hp, 120, "recover takes 1.2x")

func test_phase_change_at_66() -> void:
	var s := await _fight(Vector3(0, 0, 30))
	var d: Dragon = s[1]
	d.on_hit(1100, s[0])
	T.eq(d.hp, 2100, "hp")
	T.eq(d.phase, 2, "phase 2 below 66%")
	T.eq(d.state, &"roar", "it roars")

func test_bite_hits_player_in_circle() -> void:
	var s := await _fight(Vector3(0, 0, 6))
	var p: Player = s[0]
	var d: Dragon = s[1]
	var hits: Array[int] = []
	p.damaged.connect(func(a): hits.append(a))
	d.force_attack(0)
	await tree.physics_frame
	p.global_position += Vector3(2, 0, 0) # step 2 m off the bite spot: still inside the 3.4 m circle
	for f in 120:
		await tree.physics_frame
	T.eq(hits, [30] as Array[int], "hit once, for 30")

func test_stalks_into_range() -> void:
	var s := await _fight(Vector3(0, 0, 15))
	var p: Player = s[0]
	var d: Dragon = s[1]
	await Fixture.frames(tree, 300)
	T.ok(p._edge_dist(d) < 2.5, "body edge within 2.5 m after 5 s (got %.1f)" % p._edge_dist(d))
