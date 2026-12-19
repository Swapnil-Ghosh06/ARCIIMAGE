class_name InputBuffer
extends RefCounted
## Remembers presses briefly. A press counts only if used within WINDOW seconds, so nothing fires late.

const WINDOW := 0.3
var _pressed := {}

func press(action: StringName, now: float) -> void:
	_pressed[action] = now

## True if `action` was pressed within WINDOW seconds. Removes the press either way.
func consume(action: StringName, now: float) -> bool:
	if not _pressed.has(action):
		return false
	var t: float = _pressed[action]
	_pressed.erase(action)
	return now - t <= WINDOW
