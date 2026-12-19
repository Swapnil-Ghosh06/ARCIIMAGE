extends RefCounted
## The brain door (Mind): the local fallback, and the pure helpers that turn the fight into brain inputs.

class StubHero extends Node3D:
	var ally_index := 0
	var state: StringName = &"free"
	var vitals := Vitals.new(100.0)

func _views(alive: Array) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	for i in 4:
		v.append_array([1.0 if i in alive else 0.0, 5.0, 0.0, 1.0])
	return v

func test_local_decide_is_valid() -> void:
	var b: LocalBackend = LocalBackend.new()
	for i in 50:
		var r: int = b.decide(_views([0, 2]))
		T.ok(r & 15 < 5, "kind in range")
		T.ok(((r >> 4) & 15) in [0, 2], "target is an alive ally")
		T.ok((r >> 8) & 15 < 3, "aim in range")

func test_local_decide_none_alive() -> void:
	T.eq(LocalBackend.new().decide(_views([])), -1, "no one standing: no decision")

func test_local_journal_counts() -> void:
	var b: LocalBackend = LocalBackend.new()
	b.end_attempt(true)
	b.end_attempt(false)
	var j: Dictionary = b.journal()
	T.eq(j.attempts, 2, "attempts")
	T.eq(j.wins, 1, "wins")

func test_sector() -> void:
	T.eq(BrainViews.sector(Vector3.ZERO, 0.0, Vector3(0, 0, 5)), 0, "in front")
	T.eq(BrainViews.sector(Vector3.ZERO, 0.0, Vector3(5, 0, 0)), 1, "side")
	T.eq(BrainViews.sector(Vector3.ZERO, 0.0, Vector3(0, 0, -5)), 2, "behind")

func test_dodge_dir() -> void:
	var d := Vector3.ZERO
	var p := Vector3(0, 0, 5)
	T.eq(BrainViews.dodge_dir(d, p, Vector3(0, 0, 1)), 2, "away")
	T.eq(BrainViews.dodge_dir(d, p, Vector3(0, 0, -1)), 3, "toward")
	T.eq(BrainViews.dodge_dir(d, p, Vector3(1, 0, 0)), 0, "left of the line (positive rel)")
	T.eq(BrainViews.dodge_dir(d, p, Vector3(-1, 0, 0)), 1, "right")

func test_views_layout() -> void:
	var dragon := Node3D.new()
	var a := StubHero.new()
	a.ally_index = 1
	a.position = Vector3(0, 0, 4)
	a.vitals.hp = 50.0
	var b := StubHero.new()
	b.ally_index = 0
	b.position = Vector3(0, 0, -3)
	b.state = &"dead"
	var v: PackedFloat32Array = BrainViews.views(dragon, [a, b])
	T.eq(v.size(), 16, "4 allies x 4")
	T.eq(v[0], 0.0, "ally 0 down")
	T.near(v[1], 3.0, 0.01, "ally 0 distance")
	T.eq(v[2], 2.0, "ally 0 behind")
	T.eq(v[4], 1.0, "ally 1 alive")
	T.near(v[5], 4.0, 0.01, "ally 1 distance")
	T.eq(v[6], 0.0, "ally 1 in front")
	T.near(v[7], 0.5, 0.01, "ally 1 hp fraction")
	T.eq(v[8], 0.0, "missing ally 2 counts as down")
	for n in [dragon, a, b]:
		n.free()
