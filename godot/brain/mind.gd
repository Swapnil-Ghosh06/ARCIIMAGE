extends Node
## The only door to Varekhal's brain. On the web: the Rust brain via window.arcii. Elsewhere: LocalBackend.
## Tests replace `backend` with a FakeMind.

var backend: Object

func _ready() -> void:
	var js: JavaScriptObject = null
	# get_interface logs an error when the name is missing, so ask first (the brain wasm may have failed to load)
	if OS.has_feature("web") and JavaScriptBridge.eval("typeof window.arcii === 'object'", true):
		js = JavaScriptBridge.get_interface("arcii")
	backend = JsBackend.new(js) if js else LocalBackend.new()

func learning() -> bool: return backend is JsBackend
func decide(views: PackedFloat32Array) -> int: return backend.decide(views)
func reward(r: float) -> void: backend.reward(r)
func observe_damage(ally: int, amount: float) -> void: backend.observe_damage(ally, amount)
func observe_heal(ally: int, amount: float) -> void: backend.observe_heal(ally, amount)
func observe_dodge(dir: int) -> void: backend.observe_dodge(dir)
func observe_sector(sector: int) -> void: backend.observe_sector(sector)
func note_hit(kind: int) -> void: backend.note_hit(kind)
func end_attempt(dragon_won: bool) -> void: backend.end_attempt(dragon_won)
func journal() -> Dictionary: return backend.journal()
func forget() -> void: backend.forget()
