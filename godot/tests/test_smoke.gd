extends RefCounted
## Smoke tests: the runner works and the copied models import with their animations.

func test_math() -> void:
	T.eq(1 + 1, 2, "arithmetic")

func test_knight_has_clips() -> void:
	var scene: PackedScene = load("res://assets/Knight.glb")
	T.ok(scene != null, "Knight.glb loads")
	if scene == null:
		return
	var knight := scene.instantiate()
	var players := knight.find_children("*", "AnimationPlayer", true, false)
	T.ok(players.size() > 0, "Knight has an AnimationPlayer")
	if players.size() > 0:
		T.ok((players[0] as AnimationPlayer).has_animation("1H_Melee_Attack_Slice_Diagonal"), "has the first combo clip")
	knight.free()

func test_input_map_has_keyboard_for_every_action() -> void:
	for action in [&"move_left", &"move_right", &"move_forward", &"move_back", &"sprint", &"attack_light", &"attack_heavy",
			&"roll", &"guard", &"flask", &"lock_on", &"pause", &"cam_left", &"cam_right", &"cam_up", &"cam_down"]:
		T.ok(InputMap.has_action(action), "action %s exists" % action)
		var has_key := false
		for e in InputMap.action_get_events(action) if InputMap.has_action(action) else []:
			has_key = has_key or e is InputEventKey
		T.ok(has_key, "action %s has a key" % action)
