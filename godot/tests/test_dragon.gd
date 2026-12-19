extends RefCounted
## Telegraph shapes and the dragon's fight loop.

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
	_fake() # no attacks: this checks stalking only (random attacks like the tail sweep would stop it)
	var s := await _fight(Vector3(0, 0, 15))
	var p: Player = s[0]
	var d: Dragon = s[1]
	await Fixture.frames(tree, 300)
	T.ok(p._edge_dist(d) < 2.5, "body edge within 2.5 m after 5 s (got %.1f)" % p._edge_dist(d))

func _fake() -> FakeMind:
	_saved_mind = Mind.backend
	var f := FakeMind.new()
	Mind.backend = f
	return f

## Run physics until the dragon reaches `state` (or frames run out).
func _until(d: Dragon, state: StringName, frames := 400) -> void:
	for i in frames:
		if d.state == state:
			return
		await tree.physics_frame

func test_ring_contains() -> void:
	var t := _tele(&"ring", 8.5)
	t.setup(&"ring", 8.5, 0.0, 1.5)
	T.ok(not t.contains(Vector3(1.0, 0, 0)), "inside the inner edge is safe")
	T.ok(t.contains(Vector3(5.0, 0, 0)), "5 m is inside the ring")

func test_choose_attack_decodes_mind() -> void:
	var s := await _fight(Vector3(0, 0, 6))
	var f := _fake()
	f.next_decision = 2 | (0 << 4) | (1 << 8)
	var a: Dictionary = s[1].choose_attack()
	T.eq(a.kind, Dragon.Kind.DIVE, "kind")
	T.eq(a.target, s[0], "target is ally 0")
	T.eq(a.aim, 1, "aim")
	T.eq(f.count(&"decide"), 1, "asked the brain once")

func test_choose_attack_dead_target_falls_back() -> void:
	var s := await _fight(Vector3(0, 0, 6))
	var other := Fixture.player(root)
	other.global_position = Vector3(10, 0, 0)
	other.ally_index = 3
	other.state = &"dead"
	var f := _fake()
	f.next_decision = 0 | (3 << 4)
	var a: Dictionary = s[1].choose_attack()
	T.eq(a.target, s[0], "a downed target is swapped for the nearest standing hero")

func test_attack_reward() -> void:
	T.near(Dragon.attack_reward(40, 0, 0), 1.0, 1e-4, "dealt 40")
	T.near(Dragon.attack_reward(0, 0, 80), -1.0, 1e-4, "took 80")
	T.near(Dragon.attack_reward(20, 1, 40), 0.6, 1e-4, "mixed")
	T.near(Dragon.attack_reward(80, 1, 0), 1.0, 1e-4, "clamped")
	T.near(Dragon.attack_reward(0, 0, 0), 0.0, 1e-4, "nothing happened")

func test_reward_and_note_hit_reported() -> void:
	var s := await _fight(Vector3(0, 0, 6))
	var f := _fake()
	var d: Dragon = s[1]
	d.force_attack(Dragon.Kind.BITE)
	await _until(d, &"recover")
	T.eq(f.find(&"note_hit"), [[&"note_hit", 0]], "one bite hit reported")
	T.eq(f.count(&"reward"), 1, "one reward when the attack ends")

func test_damage_observed_with_ally() -> void:
	var s := await _fight(Vector3(0, 0, 30))
	var f := _fake()
	s[0].ally_index = 2
	s[1].on_hit(20, s[0])
	T.eq(f.find(&"observe_damage"), [[&"observe_damage", 2, 20.0]], "damage credited to ally 2")

func test_dive_hits_inside_unblockable() -> void:
	var s := await _fight(Vector3(0, 0, 6))
	var p: Player = s[0]
	var d: Dragon = s[1]
	var hits: Array[int] = []
	p.damaged.connect(func(a): hits.append(a))
	p.guard_held = true
	d.force_attack(Dragon.Kind.DIVE)
	for i in 400:
		await tree.physics_frame
		if hits.size() > 0:
			break
	T.eq(hits, [38] as Array[int], "full 38 through the guard")

func test_dive_cannot_be_hit_while_airborne() -> void:
	var s := await _fight(Vector3(0, 0, 6))
	var d: Dragon = s[1]
	d.force_attack(Dragon.Kind.DIVE)
	await Fixture.frames(tree, 60)
	T.ok(d.is_airborne(), "high in the air during the rise")
	var hp0 := d.hp
	d.on_hit(50, s[0])
	T.eq(d.hp, hp0, "no damage while airborne")

func test_tail_hits_in_ring() -> void:
	var s := await _fight(Vector3(0, 0, 5))
	var p: Player = s[0]
	var hits: Array[int] = []
	p.damaged.connect(func(a): hits.append(a))
	s[1].force_attack(Dragon.Kind.TAIL)
	await _until(s[1], &"recover")
	T.eq(hits, [26] as Array[int], "one tail hit for 26")

func test_gust_knocks_back() -> void:
	var s := await _fight(Vector3(0, 0, 6))
	var p: Player = s[0]
	var d: Dragon = s[1]
	var hits: Array[int] = []
	p.damaged.connect(func(a): hits.append(a))
	d.force_attack(Dragon.Kind.GUST)
	for i in 300:
		await tree.physics_frame
		if hits.size() > 0:
			break
	var d0 := p.global_position.distance_to(d.global_position)
	await Fixture.frames(tree, 30)
	T.eq(hits, [12] as Array[int], "gust hits for 12")
	T.ok(p.global_position.distance_to(d.global_position) - d0 > 2.0, "pushed back more than 2 m")
