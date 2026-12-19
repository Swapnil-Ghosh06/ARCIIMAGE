extends Node
## Game feel, shared by everything: hitstop (a brief freeze on impact), camera shake, floating numbers.

const COLORS := {
	&"hit": Color(1, 0.95, 0.85), &"crit": Color(1, 0.62, 0.2), &"taken": Color(1, 0.3, 0.25),
	&"heal": Color(0.45, 1, 0.55), &"dodge": Color(0.55, 0.8, 1),
}
var cam: CamRig
var _stop_until := 0

## Freeze the game for t real seconds (0.06 light hit, 0.11 heavy).
func hitstop(t: float) -> void:
	Engine.time_scale = 0.06
	_stop_until = maxi(_stop_until, Time.get_ticks_msec() + int(t * 1000.0))

func shake(k: float) -> void:
	if cam:
		cam.shake = maxf(cam.shake, k)

func number(pos: Vector3, text: String, kind: StringName) -> void:
	var scene := get_tree().current_scene if get_tree().current_scene else get_tree().root
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0011
	l.font_size = 44 if kind == &"crit" else 34
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.modulate = COLORS.get(kind, Color.WHITE)
	scene.add_child(l)
	l.global_position = pos + Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
	var tw := l.create_tween().set_ignore_time_scale(true)
	tw.set_parallel(true)
	tw.tween_property(l, "global_position", l.global_position + Vector3(0, 1.4, 0), 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.35)
	tw.chain().tween_callback(l.queue_free)

func _process(_dt: float) -> void:
	if _stop_until and Time.get_ticks_msec() >= _stop_until:
		_stop_until = 0
		Engine.time_scale = 1.0
