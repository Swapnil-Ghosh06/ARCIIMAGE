extends RefCounted
## The whole game scene: a scripted fight runs clean, and low frame rates do not slow the game down.

var tree: SceneTree
var main: Node

func cleanup() -> void:
	Engine.max_fps = 0
	Engine.time_scale = 1.0
	if main:
		main.queue_free()
		await tree.process_frame

func _start() -> Node:
	seed(7) # the local brain picks attacks at random; keep runs comparable
	main = load("res://main.tscn").instantiate()
	main.skip_title = true
	tree.root.add_child(main)
	await Fixture.frames(tree, 2)
	var p: Player = main.player
	p.use_device_input = false
	p.vitals.max_hp = 99999.0 # this test checks the loop runs, not survival
	p.vitals.hp = 99999.0
	return main

func test_smoke_main() -> void:
	await _start()
	var p: Player = main.player
	var d: Dragon = main.dragon
	var hp0 := d.hp
	var changes := 0
	var last := p.state
	p.move_input = Vector2(0, 1) # walk toward the locked-on dragon
	for f in 900:
		if f % 9 == 0:
			p.press(&"attack_light")
		if f % 120 == 60:
			p.press(&"roll")
		await tree.physics_frame
		if p.state != last:
			changes += 1
			last = p.state
	T.ok(hp0 - d.hp >= 100, "dragon lost at least 100 hp (lost %d)" % (hp0 - d.hp))
	T.ok(changes >= 15, "player state changed at least 15 times (%d)" % changes)

func test_low_fps_full_speed() -> void:
	await _start()
	Engine.max_fps = 10
	var t0 := Time.get_ticks_msec()
	var game_time := 0.0
	var ticks := 0
	var frames0 := Engine.get_process_frames()
	while Time.get_ticks_msec() - t0 < 3000:
		await tree.physics_frame
		ticks += 1
	var fps := (Engine.get_process_frames() - frames0) / 3.0
	T.ok(fps < 14.0, "the frame cap took effect (%.1f fps), so this measures low-fps behaviour" % fps)
	var real := (Time.get_ticks_msec() - t0) / 1000.0
	game_time = ticks / float(Engine.physics_ticks_per_second)
	T.near(game_time / real, 1.0, 0.1, "game time per real second at 10 fps")

## The spring arm owns the camera's distance: nothing may snap it back into the knight's head.
func test_camera_stays_behind_player() -> void:
	await _start()
	var cam: CamRig = main.cam
	Feel.shake(1.0)
	var closest := INF
	for f in 60:
		await tree.process_frame
		closest = minf(closest, cam.cam.global_position.distance_to(main.player.global_position + Vector3(0, 1.55, 0)))
	T.ok(closest > 3.0, "camera came within %.2f m of the player's head" % closest)

## The arena's invisible edge wall must not pull the camera into the knight's head near the edge.
func test_camera_ignores_invisible_edge_wall() -> void:
	await _start()
	var cam: CamRig = main.cam
	main.player.global_position = Vector3(0, 0, 20) # 5 m from the wall
	cam.yaw = 0.0 # look toward the centre: the camera sits behind, out past the wall
	cam.pitch = 0.24
	for f in 90:
		await tree.process_frame
	var d := cam.cam.global_position.distance_to(main.player.global_position + Vector3(0, 1.55, 0))
	T.ok(d > 7.0, "camera kept its distance (%.2f m)" % d)
