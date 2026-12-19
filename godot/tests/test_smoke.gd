extends RefCounted
## Smoke tests: the runner works and the copied models import with their animations.

func test_math() -> void:
	T.eq(1 + 1, 2, "arithmetic")

func test_every_hero_has_the_combat_clips() -> void:
	for hero in ["knight", "barbarian", "mage", "rogue"]:
		var scene: PackedScene = load("res://assets/heroes/%s.scn" % hero)
		T.ok(scene != null, "%s loads" % hero)
		if scene == null:
			continue
		var n := scene.instantiate()
		var ap: AnimationPlayer = n.find_children("*", "AnimationPlayer", true, false).front()
		for clip in ["Idle", "1H_Melee_Attack_Slice_Diagonal", "Dodge_Left", "Blocking", "Spellcast_Shoot", "Death_A"]:
			T.ok(ap != null and ap.has_animation(clip), "%s has %s" % [hero, clip])
		n.free()

func test_input_map_has_keyboard_for_every_action() -> void:
	for action in [&"move_left", &"move_right", &"move_forward", &"move_back", &"sprint", &"attack_light", &"attack_heavy",
			&"roll", &"guard", &"flask", &"lock_on", &"pause", &"cam_left", &"cam_right", &"cam_up", &"cam_down"]:
		T.ok(InputMap.has_action(action), "action %s exists" % action)
		var has_key := false
		for e in InputMap.action_get_events(action) if InputMap.has_action(action) else []:
			has_key = has_key or e is InputEventKey
		T.ok(has_key, "action %s has a key" % action)
