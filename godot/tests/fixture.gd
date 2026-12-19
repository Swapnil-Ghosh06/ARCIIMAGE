class_name Fixture
extends RefCounted
## Builds a tiny test world: a floor, the player at the origin facing +Z, optional dummy ahead.

static func world(tree: SceneTree) -> Node3D:
	var root := Node3D.new()
	root.name = "TestWorld"
	tree.root.add_child(root)
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	shape.position.y = -0.5
	floor.add_child(shape)
	root.add_child(floor)
	return root

static func player(root: Node3D) -> Player:
	var p: Player = load("res://actors/player.tscn").instantiate()
	p.use_device_input = false
	root.add_child(p)
	return p

static func dummy(root: Node3D, pos: Vector3) -> Node3D:
	var d: Node3D = load("res://actors/target_dummy.tscn").instantiate()
	root.add_child(d)
	d.global_position = pos
	return d

static func frames(tree: SceneTree, n: int) -> void:
	for i in n:
		await tree.physics_frame

static func dragon(root: Node3D, pos: Vector3) -> Dragon:
	var d: Dragon = load("res://actors/dragon.tscn").instantiate()
	root.add_child(d)
	d.global_position = pos
	return d

static func companion(root: Node3D, role: StringName, pos: Vector3, leader: Node3D = null) -> Companion:
	var c: Companion = load("res://actors/companion.tscn").instantiate()
	c.role = role
	c.leader = leader
	root.add_child(c)
	c.global_position = pos
	return c
