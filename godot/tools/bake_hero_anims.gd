extends SceneTree
## Bakes the KayKit combat clips onto the Quaternius hero skeleton (UE-style bone names), so the adult
## heroes keep the full move set (combos, blocks, four dodges, spells). Retarget by world-space delta from
## rest: target_global = (source_global * source_rest_global^-1) * target_rest_global.
## Run: godot --headless --path godot --script tools/bake_hero_anims.gd -- <source.glb> <target.gltf> <out.res>

const MAP := {
	"hips": "pelvis", "spine": "spine_01", "chest": "spine_03", "head": "Head",
	"upperarm.l": "upperarm_l", "lowerarm.l": "lowerarm_l", "wrist.l": "hand_l",
	"upperarm.r": "upperarm_r", "lowerarm.r": "lowerarm_r", "wrist.r": "hand_r",
	"upperleg.l": "thigh_l", "lowerleg.l": "calf_l", "foot.l": "foot_l", "toes.l": "ball_l",
	"upperleg.r": "thigh_r", "lowerleg.r": "calf_r", "foot.r": "foot_r", "toes.r": "ball_r",
}
const CLIPS := ["1H_Melee_Attack_Slice_Diagonal", "1H_Melee_Attack_Slice_Horizontal", "1H_Melee_Attack_Chop", "1H_Ranged_Shoot",
	"2H_Melee_Attack_Spin", "Block_Hit", "Blocking", "Death_A", "Dodge_Backward", "Dodge_Forward", "Dodge_Left", "Dodge_Right",
	"Dualwield_Melee_Attack_Chop", "Dualwield_Melee_Attack_Slice", "Hit_A", "Hit_B", "Idle", "Interact", "Lie_StandUp",
	"Running_A", "Running_B", "Running_Strafe_Left", "Running_Strafe_Right", "Spellcast_Raise", "Spellcast_Shoot",
	"Spellcast_Long", "Use_Item", "Walking_A", "Walking_Backwards"]
const LOOPS := ["Idle", "Running_A", "Running_B", "Running_Strafe_Left", "Running_Strafe_Right", "Walking_A", "Walking_Backwards", "Blocking"]
const FPS := 30.0
## Chibi clips hold the arms ~45 deg out to clear a wide body; adult proportions want them closer in.
const ARM_IN := 0.55

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var src: Node3D = load(a[0]).instantiate()
	var dst: Node3D = load(a[1]).instantiate()
	get_root().add_child(src)
	get_root().add_child(dst)
	await process_frame
	var ss: Skeleton3D = src.find_children("*", "Skeleton3D", true, false)[0]
	var ts: Skeleton3D = dst.find_children("*", "Skeleton3D", true, false)[0]
	var ap: AnimationPlayer = src.find_children("*", "AnimationPlayer", true, false)[0]
	var sb := ss.global_transform.basis.orthonormalized().get_rotation_quaternion()
	var tb := tb_of(ts)
	var s_rest := globals(ss, true)
	var t_rest := globals(ts, true)
	var height_ratio := t_rest[ts.find_bone("pelvis")].origin.y / s_rest[ss.find_bone("hips")].origin.y
	var lib := AnimationLibrary.new()
	var track_root := str(dst.get_path_to(ts))
	for clip in CLIPS:
		if not ap.has_animation(clip):
			push_warning("missing " + clip)
			continue
		var src_anim := ap.get_animation(clip)
		var out := Animation.new()
		out.length = src_anim.length
		out.loop_mode = Animation.LOOP_LINEAR if clip in LOOPS else Animation.LOOP_NONE
		var tracks := {}
		for t_name in MAP.values():
			var ti := out.add_track(Animation.TYPE_ROTATION_3D)
			out.track_set_path(ti, "%s:%s" % [track_root, t_name])
			tracks[t_name] = ti
		var hips_pos := out.add_track(Animation.TYPE_POSITION_3D)
		out.track_set_path(hips_pos, "%s:pelvis" % track_root)
		ap.play(clip)
		var n := int(ceil(src_anim.length * FPS))
		for f in n + 1:
			var t := minf(f / FPS, src_anim.length)
			ap.seek(t, true)
			var s_now := globals(ss, false)
			# walk the target hierarchy in order so each bone's parent global is final before the child
			var t_now: Array[Transform3D] = []
			t_now.resize(ts.get_bone_count())
			for b in ts.get_bone_count():
				var parent := ts.get_bone_parent(b)
				var pg := t_now[parent] if parent >= 0 else Transform3D()
				var local := ts.get_bone_rest(b)
				var bname := ts.get_bone_name(b)
				var sname = MAP.find_key(bname)
				if sname != null:
					var si := ss.find_bone(sname)
					var delta_w := (sb * s_now[si].basis.get_rotation_quaternion()) * (sb * s_rest[si].basis.get_rotation_quaternion()).inverse()
					var want_w := delta_w * (tb * t_rest[b].basis.get_rotation_quaternion())
					if bname == "upperarm_l" or bname == "upperarm_r":
						want_w = Quaternion(Vector3.FORWARD, ARM_IN if bname == "upperarm_l" else -ARM_IN) * want_w
					var want := tb.inverse() * want_w # back to target skeleton space
					var lq := pg.basis.get_rotation_quaternion().inverse() * want
					local.basis = Basis(lq.normalized())
					out.rotation_track_insert_key(tracks[bname], t, lq.normalized())
					if bname == "pelvis":
						var d := sb * (s_now[si].origin - s_rest[si].origin) * height_ratio
						var p := ts.get_bone_rest(b).origin + (pg.basis.inverse() * (tb.inverse() * d))
						local.origin = p
						out.position_track_insert_key(hips_pos, t, p)
				t_now[b] = pg * local
		lib.add_animation(clip, out)
	ResourceSaver.save(lib, a[2], ResourceSaver.FLAG_COMPRESS)
	print("baked %d clips -> %s" % [lib.get_animation_list().size(), a[2]])
	quit()

func tb_of(sk: Skeleton3D) -> Quaternion:
	return sk.global_transform.basis.orthonormalized().get_rotation_quaternion()

## Skeleton-space transforms of every bone, from the rest or the current pose.
func globals(sk: Skeleton3D, rest: bool) -> Array[Transform3D]:
	var g: Array[Transform3D] = []
	g.resize(sk.get_bone_count())
	for b in sk.get_bone_count():
		var l := sk.get_bone_rest(b) if rest else sk.get_bone_pose(b)
		var p := sk.get_bone_parent(b)
		g[b] = g[p] * l if p >= 0 else l
	return g
