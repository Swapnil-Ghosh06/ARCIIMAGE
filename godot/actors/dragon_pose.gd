class_name DragonPose
extends SkeletonModifier3D
## Procedural layer on top of the dragon's clips: the model ships idle/walk/run/fly/sit only, so bites,
## breath and roars come from opening the jaw and bending the neck here. Targets ease in, never snap.

var jaw := 0.0        # 0 shut .. 1 wide open
var neck_pitch := 0.0 # radians over the whole neck; negative raises the head
var neck_yaw := 0.0

var _neck: Array[int] = []
var _jaw := -1
var _cur := Vector3.ZERO # jaw, pitch, yaw as shown

static func bone(sk: Skeleton3D, prefix: String) -> int:
	for i in sk.get_bone_count():
		if sk.get_bone_name(i).begins_with(prefix):
			return i
	return -1

func _ready() -> void:
	var sk := get_skeleton()
	for i in 5:
		var b := bone(sk, "DEF-neck" + ("" if i == 0 else ".%03d" % i) + "_")
		if b >= 0:
			_neck.append(b)
	_jaw = bone(sk, "DEF-Bone_")

func _process_modification_with_delta(dt: float) -> void:
	var sk := get_skeleton()
	_cur = _cur.lerp(Vector3(jaw, neck_pitch, neck_yaw), minf(1.0, dt * 10.0))
	if _neck.size() > 0:
		var q := Quaternion(Vector3.RIGHT, _cur.y / _neck.size()) * Quaternion(Vector3.FORWARD, _cur.z / _neck.size())
		for b in _neck:
			sk.set_bone_pose_rotation(b, sk.get_bone_pose_rotation(b) * q)
	if _jaw >= 0:
		sk.set_bone_pose_rotation(_jaw, sk.get_bone_pose_rotation(_jaw) * Quaternion(Vector3.RIGHT, _cur.x * 0.6))
