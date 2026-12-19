extends SceneTree
## Builds res://assets/heroes/<hero>.tscn from Quaternius CC0 parts (outfit + head cut from the base body +
## hair) and KayKit weapons, with the baked clip library. Run after tools/bake_hero_anims.gd:
## godot --headless --path godot --script tools/build_heroes.gd

const SRC := "res://assets/heroes/src/"
const WEAPON_SCALE := 0.5
const HEROES := {
	"knight": { outfit = "Male_Ranger", base = "Superhero_Male_FullBody", tex = "T_Ranger_BaseColor", hide = ["Male_Ranger_Head_Hood"],
		hair = ["Hair_SimpleParted", "Eyebrows_Regular"], lib = "male", weapons = [["Knight", "1H_Sword", "hand_r"], ["Knight", "Badge_Shield", "hand_l"]] },
	"barbarian": { outfit = "Male_Peasant", base = "Superhero_Male_FullBody", tex = "T_Peasant_3_BaseColor", hide = [],
		hair = ["Hair_Beard", "Eyebrows_Regular"], lib = "male", weapons = [["Barbarian", "1H_Axe", "hand_r"], ["Barbarian", "1H_Axe_Offhand", "hand_l"]] },
	"mage": { outfit = "Female_Peasant", base = "Superhero_Female_FullBody", tex = "T_Peasant_2_BaseColor", hide = [],
		hair = ["Hair_Long", "Eyebrows_Female"], lib = "female", weapons = [["Mage", "2H_Staff", "hand_r"]] },
	"rogue": { outfit = "Female_Ranger", base = "Superhero_Female_FullBody", tex = "T_Ranger_3_BaseColor", hide = [],
		hair = ["Eyebrows_Female"], lib = "female", weapons = [["Rogue", "1H_Crossbow", "hand_r"], ["Rogue", "Knife", "hand_l"]] },
}

func _initialize() -> void:
	await process_frame
	for hero in HEROES:
		await build(hero, HEROES[hero])
	quit()

func build(hero: String, cfg: Dictionary) -> void:
	var root := HeroLook.new()
	root.name = hero.capitalize()
	root.hide_parts = PackedStringArray(cfg.hide)
	root.outfit_texture = load(SRC + cfg.tex + ".png")
	var body: Node3D = load(SRC + cfg.outfit + ".gltf").instantiate()
	body.name = "Body"
	root.add_child(body)
	body.owner = root
	get_root().add_child(root)
	var sk: Skeleton3D = body.find_children("*", "Skeleton3D", true, false)[0]
	sk.reset_bone_poses()
	# head, eyes and brows from the base body (the outfit covers the rest)
	var base: Node3D = load(SRC + cfg.base + ".gltf").instantiate()
	get_root().add_child(base)
	for bm in base.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = bm.mesh
		if bm.name.begins_with("Super") or bm.name.begins_with("SuperHero"):
			mesh = head_only(bm.mesh, sk, cfg.base)
		var mi := MeshInstance3D.new()
		mi.name = "Head" if mesh != bm.mesh else String(bm.name)
		mi.mesh = mesh if mesh != bm.mesh else bm.mesh.duplicate() # own copy: a reference would ship the whole base body
		mi.skin = bm.skin
		root.add_child(mi)
		mi.owner = root
		mi.skeleton = mi.get_path_to(sk)
	base.queue_free()
	# hair rides the head bone; the parts are modelled in place at the rest pose
	var head := sk.find_bone("Head")
	var head_rest := sk.get_bone_global_rest(head)
	for h in cfg.hair:
		var att := BoneAttachment3D.new()
		att.name = h
		root.add_child(att)
		att.owner = root
		att.use_external_skeleton = true
		att.external_skeleton = att.get_path_to(sk)
		att.bone_name = "Head"
		var hm: Node3D = load(SRC + h + ".gltf").instantiate()
		for mi in hm.find_children("*", "MeshInstance3D", true, false):
			var c := MeshInstance3D.new()
			c.name = mi.name
			c.mesh = mi.mesh.duplicate()
			c.transform = head_rest.affine_inverse() * mi.transform
			att.add_child(c)
			c.owner = root
		hm.free()
	for w in cfg.weapons:
		await add_weapon(root, sk, w[0], w[1], w[2])
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	root.add_child(ap)
	ap.owner = root
	ap.root_node = NodePath("../Body") # clip tracks are relative to the outfit scene root
	ap.add_animation_library(&"", load("res://assets/heroes/clips_%s.res" % cfg.lib))
	var ps := PackedScene.new()
	ps.pack(root)
	ResourceSaver.save(ps, "res://assets/heroes/%s.scn" % hero, ResourceSaver.FLAG_COMPRESS)
	print("built ", hero)
	root.queue_free()

## Triangles of the base body weighted mostly to the head or neck: the face, ears and scalp.
func head_only(src: Mesh, sk: Skeleton3D, cache: String) -> Mesh:
	var path := "res://assets/heroes/head_%s.res" % cache.to_lower()
	var keep_bones := [sk.find_bone("Head"), sk.find_bone("neck_01")]
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var a := src.surface_get_arrays(s)
		var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var per := bones.size() / (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		for t in range(0, idx.size(), 3):
			var ok := true
			for k in 3:
				var v := idx[t + k]
				var w := 0.0
				for j in per:
					if bones[v * per + j] in keep_bones:
						w += weights[v * per + j]
				if w < 0.5:
					ok = false
					break
			if ok:
				kept.append_array([idx[t], idx[t + 1], idx[t + 2]])
		a = compact(a, kept, per)
		for c in range(Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM3 + 1):
			a[c] = null # unused extra channels; their format flags would have to travel with them
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0)
		out.surface_set_material(s, src.surface_get_material(s))
	ResourceSaver.save(out, path, ResourceSaver.FLAG_COMPRESS)
	return load(path)

## Keeps only the vertices the kept triangles use, re-indexed.
func compact(a: Array, idx: PackedInt32Array, per: int) -> Array:
	var remap := {}
	var order := PackedInt32Array()
	for v in idx:
		if not remap.has(v):
			remap[v] = order.size()
			order.append(v)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	var widths := { Mesh.ARRAY_VERTEX: 1, Mesh.ARRAY_NORMAL: 1, Mesh.ARRAY_TANGENT: 4, Mesh.ARRAY_TEX_UV: 1, Mesh.ARRAY_TEX_UV2: 1,
		Mesh.ARRAY_COLOR: 1, Mesh.ARRAY_BONES: per, Mesh.ARRAY_WEIGHTS: per }
	for k in widths:
		if a[k] == null:
			continue
		var src = a[k]
		var dst = src.duplicate()
		dst.resize(order.size() * widths[k])
		for i in order.size():
			for j in widths[k]:
				dst[i * widths[k] + j] = src[order[i] * widths[k] + j]
		out[k] = dst
	var ni := PackedInt32Array()
	for v in idx:
		ni.append(remap[v])
	out[Mesh.ARRAY_INDEX] = ni
	return out

## A KayKit weapon, keeping its world orientation relative to the hand at rest (both rigs rest in a T-pose
## facing +Z, and the retarget preserves world-space hand rotation).
func add_weapon(root: Node3D, sk: Skeleton3D, from: String, mesh_name: String, bone: String) -> void:
	var src: Node3D = load("res://tools/src/%s.glb" % from).instantiate()
	get_root().add_child(src)
	await process_frame
	var ssk: Skeleton3D = src.find_children("*", "Skeleton3D", true, false)[0]
	ssk.reset_bone_poses()
	var wm: MeshInstance3D = src.find_child(mesh_name, true, false)
	var hand_s := ssk.global_transform * ssk.get_bone_global_rest(ssk.find_bone("hand." + bone.right(1)))
	var g := wm.global_transform
	var hand_t := sk.get_bone_global_rest(sk.find_bone(bone))
	var world := Transform3D(g.basis.scaled_local(Vector3.ONE * WEAPON_SCALE), hand_t.origin + (g.origin - hand_s.origin) * WEAPON_SCALE)
	var att := BoneAttachment3D.new()
	att.name = mesh_name
	root.add_child(att)
	att.owner = root
	att.use_external_skeleton = true
	att.external_skeleton = att.get_path_to(sk)
	att.bone_name = bone
	var c := MeshInstance3D.new()
	c.name = "Mesh"
	c.mesh = wm.mesh.duplicate()
	for i in c.mesh.get_surface_count(): # point at the shipped copy of the palette texture, not tools/src
		var m := c.mesh.surface_get_material(i) as StandardMaterial3D
		if m and m.albedo_texture:
			var o := m.duplicate() as StandardMaterial3D
			o.albedo_texture = load("res://assets/heroes/weapons/" + m.albedo_texture.resource_path.get_file())
			c.mesh.surface_set_material(i, o)
	c.transform = hand_t.affine_inverse() * world
	att.add_child(c)
	c.owner = root
	src.free()
