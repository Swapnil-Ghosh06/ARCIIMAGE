class_name HeroLook
extends Node3D
## Applied at load so the hero scene can reference its outfit instead of storing a copy of it:
## which outfit parts to hide, and the outfit's color variant.

@export var hide_parts: PackedStringArray = []
@export var outfit_texture: Texture2D

func _ready() -> void:
	for mi in find_child("Body").find_children("*", "MeshInstance3D", true, false):
		if mi.name in hide_parts:
			mi.visible = false
			continue
		if outfit_texture == null or mi.get_parent().name != "Skeleton3D" or mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s) as StandardMaterial3D
			if m and m.albedo_texture and m.resource_name.begins_with("MI_") and not m.resource_name.begins_with("MI_Superhero") and not m.resource_name.begins_with("MI_Hair") and not m.resource_name.begins_with("MI_Eyes"):
				var o := m.duplicate() as StandardMaterial3D
				o.albedo_texture = outfit_texture
				mi.set_surface_override_material(s, o)
