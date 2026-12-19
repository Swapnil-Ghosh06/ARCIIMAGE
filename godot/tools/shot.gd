extends SceneTree
## Renders a model to a PNG for look checks: godot --path godot --script tools/shot.gd -- <res path> <out.png> [anim] [time] [yaw]
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.12, 0.1, 0.1)
	env.environment.ambient_light_color = Color(0.6, 0.55, 0.5)
	env.environment.ambient_light_energy = 0.6
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6, 0)
	sun.light_energy = 1.6
	root.add_child(sun)
	var m: Node3D = load(a[0]).instantiate()
	root.add_child(m)
	var ap: AnimationPlayer = m.find_children("*", "AnimationPlayer", true, false).front() if m.find_children("*", "AnimationPlayer", true, false) else null
	if a.size() > 5: # extra library (baked hero clips)
		ap = AnimationPlayer.new()
		m.add_child(ap)
		ap.root_node = NodePath("..")
		ap.add_animation_library(&"", load(a[5]))
	if ap:
		print("anims: ", ap.get_animation_list())
		if a.size() > 2:
			ap.play(a[2])
			ap.seek(float(a[3]) if a.size() > 3 else 0.5, true)
	m.rotation.y = float(a[4]) if a.size() > 4 else 0.6
	await process_frame
	var box := AABB()
	var first := true
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	print("size: ", box.size)
	var cam := Camera3D.new()
	root.add_child(cam)
	var c := box.get_center()
	var r := box.size.length()
	cam.look_at_from_position(c + Vector3(r * 0.3, r * 0.1, r * 1.1), c)
	for i in 6:
		await process_frame
	get_root().get_texture().get_image().save_png(a[1])
	quit()
