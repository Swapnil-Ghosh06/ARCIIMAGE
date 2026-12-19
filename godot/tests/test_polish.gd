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

func test_gear_hides_novelty_hats() -> void:
	root = Fixture.world(tree)
	var c := Fixture.companion(root, &"healer", Vector3.ZERO)
	await Fixture.frames(tree, 1)
	var hat: Node3D = c.model.find_child("Mage_Hat", true, false)
	var wand: Node3D = c.model.find_child("1H_Wand", true, false)
	T.ok(hat != null and not hat.visible, "the cone hat is hidden")
	T.ok(wand != null and wand.visible, "the wand stays")
