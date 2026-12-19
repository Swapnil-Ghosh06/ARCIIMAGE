extends SceneTree
## Headless test runner: godot --headless --path godot --script tests/run_tests.gd [-- name_filter]
## Runs every test_* method of every res://tests/test_*.gd, prints PASS/FAIL, exits 1 on any failure.

## Records engine and script errors so a test that crashes counts as a failure, never a silent pass.
class ErrorLog extends Logger:
	var errors: Array[String] = []
	var _mutex := Mutex.new()
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _backtrace: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		_mutex.lock()
		errors.append("%s (%s:%d %s)" % [rationale if rationale else code, file.get_file(), line, function])
		_mutex.unlock()

var log := ErrorLog.new()

func _initialize() -> void:
	OS.add_logger(log)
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
		log.errors.clear()
		var script: GDScript = load("res://tests/" + file)
		if script == null or not script.can_instantiate():
			failed += 1
			print("FAIL ", file, ": does not compile: ", "; ".join(log.errors))
			continue
		for m in script.get_script_method_list():
			var name: String = m.name
			if not name.begins_with("test_") or (filter and not name.contains(filter)):
				continue
			var suite: Object = script.new()
			if "tree" in suite:
				suite.tree = self
			T.failures.clear()
			log.errors.clear()
			await suite.call(name)
			if suite.has_method("cleanup"):
				await suite.cleanup()
			for err in log.errors:
				T.failures.append("error: " + err)
			if T.failures.is_empty():
				passed += 1
				print("PASS ", name)
			else:
				failed += 1
				print("FAIL ", name, ": ", "; ".join(T.failures))
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
