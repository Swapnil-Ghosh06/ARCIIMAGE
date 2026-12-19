class_name Gear
extends SkeletonModifier3D
## Dresses a KayKit hero for this world: one loadout per hero (the packs ship every weapon at once),
## no novelty hats, and a smaller head so the squad reads as grim adventurers, not toys.

const KEEP := {
	"Knight": ["1H_Sword", "Badge_Shield"],
	"Barbarian": ["1H_Axe", "1H_Axe_Offhand"],
	"Mage": ["1H_Wand", "Spellbook"],
	"Rogue": ["1H_Crossbow", "Knife"],
}
const PROPS := ["Sword", "Axe", "Wand", "Spellbook", "Crossbow", "Knife", "Shield", "Staff", "Mug", "Throwable", "_Hat"]
const HEAD_SCALE := 0.82

var _head := -1

static func dress(model: Node3D, hero: String) -> void:
	var keep: Array = KEEP.get(hero, [])
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if mi.name in keep:
			continue
		for p in PROPS:
			if p in mi.name:
				mi.visible = false
				break
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false).front()
	if sk:
		var g := Gear.new()
		g.name = "Gear"
		sk.add_child(g)

func _ready() -> void:
	var sk := get_skeleton()
	if sk:
		_head = sk.find_bone("head")

func _process_modification_with_delta(_dt: float) -> void:
	var sk := get_skeleton()
	if sk and _head >= 0:
		sk.set_bone_pose_scale(_head, Vector3.ONE * HEAD_SCALE)
