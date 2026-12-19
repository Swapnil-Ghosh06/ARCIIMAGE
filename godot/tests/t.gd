class_name T
extends RefCounted
## Tiny assertion helpers. Failures collect here; the runner reads and clears them per test.

static var failures: Array[String] = []

static func ok(cond: bool, msg: String = "") -> void:
	if not cond:
		failures.append(msg if msg else "expected true")

static func eq(a: Variant, b: Variant, msg: String = "") -> void:
	if a != b:
		failures.append("%s: expected %s, got %s" % [msg, str(b), str(a)])

static func near(a: float, b: float, eps: float, msg: String = "") -> void:
	if absf(a - b) > eps:
		failures.append("%s: expected %s ±%s, got %s" % [msg, str(b), str(eps), str(a)])
