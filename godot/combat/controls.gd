extends Node
## Registers every input action from code, so the bindings live in one readable place.
## Every action has a keyboard key (trackpad players), plus mouse and gamepad where it fits.

const KEYS := {
	&"move_left": [KEY_A], &"move_right": [KEY_D], &"move_forward": [KEY_W], &"move_back": [KEY_S],
	&"sprint": [KEY_SHIFT], &"attack_light": [KEY_J], &"attack_heavy": [KEY_K], &"roll": [KEY_SPACE],
	&"guard": [KEY_Q], &"flask": [KEY_F], &"lock_on": [KEY_TAB], &"pause": [KEY_ESCAPE], &"confirm": [KEY_ENTER], &"interact": [KEY_E], &"spell": [KEY_R],
	&"cam_left": [KEY_LEFT], &"cam_right": [KEY_RIGHT], &"cam_up": [KEY_UP], &"cam_down": [KEY_DOWN],
}
const MOUSE := { &"attack_light": MOUSE_BUTTON_LEFT, &"attack_heavy": MOUSE_BUTTON_RIGHT }
const PAD := {
	&"attack_light": JOY_BUTTON_X, &"attack_heavy": JOY_BUTTON_Y, &"roll": JOY_BUTTON_B, &"confirm": JOY_BUTTON_A,
	&"guard": JOY_BUTTON_LEFT_SHOULDER, &"flask": JOY_BUTTON_DPAD_UP, &"lock_on": JOY_BUTTON_RIGHT_STICK,
	&"pause": JOY_BUTTON_START, &"sprint": JOY_BUTTON_LEFT_STICK, &"interact": JOY_BUTTON_RIGHT_SHOULDER, &"spell": JOY_BUTTON_DPAD_RIGHT,
}

func _init() -> void:
	for action in KEYS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		for k in KEYS[action]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)
	for action in MOUSE:
		var m := InputEventMouseButton.new()
		m.button_index = MOUSE[action]
		InputMap.action_add_event(action, m)
	for action in PAD:
		var j := InputEventJoypadButton.new()
		j.button_index = PAD[action]
		InputMap.action_add_event(action, j)
