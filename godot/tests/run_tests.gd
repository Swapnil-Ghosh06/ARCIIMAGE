extends SceneTree
## Headless test runner: godot --headless --path godot --script tests/run_tests.gd [-- name_filter]
## Runs every test_* method of every res://tests/test_*.gd, prints PASS/FAIL, exits 1 on any failure.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	var failed := 0
	var passed := 0
	for file in DirAccess.get_files_at("res://tests"):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		var script: GDScript = load("res://tests/" + file)
		for m in script.get_script_method_list():
			var name: String = m.name
			if not name.begins_with("test_") or (filter and not name.contains(filter)):
				continue
			var suite: Object = script.new()
			if "tree" in suite:
				suite.tree = self
			T.failures.clear()
			await suite.call(name)
			if suite.has_method("cleanup"):
				await suite.cleanup()
			if T.failures.is_empty():
				passed += 1
				print("PASS ", name)
			else:
				failed += 1
				print("FAIL ", name, ": ", "; ".join(T.failures))
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
