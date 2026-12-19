class_name JsBackend
extends RefCounted
## The real Rust brain, through window.arcii (defined by web_shell.html around the wasm-bindgen Brain).

var _js: JavaScriptObject

func _init(js: JavaScriptObject) -> void:
	_js = js

func decide(views: PackedFloat32Array) -> int:
	var parts := PackedStringArray()
	for f in views:
		parts.append(str(f))
	return int(_js.decide(",".join(parts))) # arrays don't cross JavaScriptBridge; a CSV string does

func reward(r: float) -> void: _js.reward(r)
func observe_damage(ally: int, amount: float) -> void: _js.observe_damage(ally, amount)
func observe_heal(ally: int, amount: float) -> void: _js.observe_heal(ally, amount)
func observe_dodge(dir: int) -> void: _js.observe_dodge(dir)
func observe_sector(sector: int) -> void: _js.observe_sector(sector)
func note_hit(kind: int) -> void: _js.note_hit(kind)
func end_attempt(dragon_won: bool) -> void: _js.end_attempt(dragon_won)
func forget() -> void: _js.forget()

func journal() -> Dictionary:
	var j = JSON.parse_string(str(_js.journal()))
	return j if j is Dictionary else { attempts = 0, wins = 0, lines = [] }
