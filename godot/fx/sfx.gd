extends Node
## Every sound in the game. Streams are our own, made by tools/make_sfx.py (CC0).

const EVENTS: Array[StringName] = [&"swing", &"swing_heavy", &"hit", &"hit_heavy", &"roll", &"block", &"heal",
	&"roar", &"growl", &"slam", &"fire", &"whoosh", &"arrow", &"bolt", &"ambient"]
const LOOPS: Array[StringName] = [&"fire", &"ambient"]

## How many times each sound has played: tests and the debug overlay read it.
var played: Dictionary = {}
var _streams: Dictionary = {}
var _loops: Dictionary = {}

func stream(e: StringName) -> AudioStream:
	if not _streams.has(e):
		var s: AudioStreamWAV = load("res://assets/sfx/%s.wav" % e)
		if s and e in LOOPS:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_end = s.get_length() * s.mix_rate
		_streams[e] = s
	return _streams[e]

## One-shot. With `at`, the sound sits in the world; otherwise it plays flat. Pitch jitters so repeats don't drone.
func play(e: StringName, at := Vector3.INF, vol_db := 0.0, pitch := 1.0) -> void:
	played[e] = played.get(e, 0) + 1
	var p: Node
	if at == Vector3.INF:
		p = AudioStreamPlayer.new()
	else:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 14.0
		p3.max_db = 6.0
		p = p3
	p.stream = stream(e)
	p.volume_db = vol_db
	p.pitch_scale = pitch * randf_range(0.93, 1.07)
	p.finished.connect(p.queue_free)
	var host := get_tree().current_scene if get_tree().current_scene and at != Vector3.INF else self
	host.add_child(p)
	if at != Vector3.INF:
		p.global_position = at
	p.play()

## Start or stop a looping sound owned by `owner`: placed in the world for a Node3D, flat otherwise.
func loop(e: StringName, on: bool, owner: Node, vol_db := 0.0) -> void:
	var key := [e, owner]
	if not on:
		if _loops.has(key) and is_instance_valid(_loops[key]):
			_loops[key].queue_free()
		_loops.erase(key)
		return
	if _loops.has(key) and is_instance_valid(_loops[key]):
		return
	if DisplayServer.get_name() == "headless":
		return # shortcut: headless dummy audio never releases a looping playback (exit leak); no one hears it there
	var p: Node = AudioStreamPlayer3D.new() if owner is Node3D else AudioStreamPlayer.new()
	if owner is Node3D:
		p.unit_size = 16.0
	p.stream = stream(e)
	p.volume_db = vol_db
	owner.add_child(p)
	p.play()
	_loops[key] = p
	p.tree_exiting.connect(func(): _loops.erase(key))

