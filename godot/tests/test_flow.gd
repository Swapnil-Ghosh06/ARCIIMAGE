extends RefCounted
## Attempts, brain observers and the journal screens, driven through the real main scene.

var tree: SceneTree
var main: Node
var fake: FakeMind
var _saved_mind: Object

func cleanup() -> void:
	Engine.time_scale = 1.0
	if _saved_mind:
		Mind.backend = _saved_mind
		_saved_mind = null
	if main:
		main.queue_free()
		await tree.process_frame

func _start() -> Node:
	_saved_mind = Mind.backend
	fake = FakeMind.new()
	Mind.backend = fake
	main = load("res://main.tscn").instantiate()
	main.skip_title = true
	tree.root.add_child(main)
	await Fixture.frames(tree, 2)
	main.player.use_device_input = false
	return main

func _kill_player() -> void:
	main.player.receive_hit(99999, main.dragon.global_position, 0.0, true)

func test_player_fall_ends_attempt_won() -> void:
	await _start()
	_kill_player()
	await Fixture.frames(tree, 2)
	T.eq(fake.find(&"end_attempt"), [[&"end_attempt", true]], "the dragon won this attempt")

func test_dragon_death_ends_attempt_lost() -> void:
	await _start()
	main.dragon.on_hit(99999, main.player)
	await Fixture.frames(tree, 2)
	T.eq(fake.find(&"end_attempt"), [[&"end_attempt", false]], "the dragon lost")

func test_restart_from_pause_counts_as_loss() -> void:
	await _start()
	main._pause(true)
	main._retry()
	T.eq(fake.find(&"end_attempt"), [[&"end_attempt", true]], "quitting mid-fight counts for the dragon")

func test_one_end_attempt_per_attempt() -> void:
	await _start()
	_kill_player()
	main._retry()
	await Fixture.frames(tree, 2)
	T.eq(fake.count(&"end_attempt"), 1, "one end_attempt for one attempt")

func test_sector_observed_periodically() -> void:
	await _start()
	await Fixture.frames(tree, 150)
	T.ok(fake.count(&"observe_sector") >= 3, "sector every 0.8 s (got %d)" % fake.count(&"observe_sector"))

func test_roll_observed_as_dodge() -> void:
	await _start()
	main.player.press(&"roll")
	await Fixture.frames(tree, 3)
	T.eq(fake.count(&"observe_dodge"), 1, "one dodge observed")

func test_fallen_screen_lists_journal() -> void:
	await _start()
	fake.journal_data = { attempts = 3, wins = 2, lines = ["It saw you roll left.", "It learned your rhythm."] }
	_kill_player()
	await tree.create_timer(2.5).timeout
	var texts: Array = main.screens.pages[&"fallen"].find_children("*", "Label", true, false).map(func(l): return l.text)
	T.ok("It saw you roll left." in texts and "It learned your rhythm." in texts, "journal lines shown")
	T.ok(texts.any(func(t): return t.begins_with("Attempt 3.")), "attempt line shown")
