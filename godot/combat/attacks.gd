class_name Attacks
extends RefCounted
## The knight's attacks. Values carried over from the Three.js version (web/src/units.js).

const LIGHT: Array[Dictionary] = [
	{ clip = &"1H_Melee_Attack_Slice_Diagonal", dmg = 22, hit_at = 0.36, speed = 1.35, stam = 9, heavy = false, arc = 2.2 },
	{ clip = &"1H_Melee_Attack_Slice_Horizontal", dmg = 24, hit_at = 0.36, speed = 1.35, stam = 9, heavy = false, arc = 2.6 },
	{ clip = &"Dualwield_Melee_Attack_Chop", dmg = 36, hit_at = 0.44, speed = 1.2, stam = 12, heavy = true, arc = 1.8 },
]
const HEAVY: Dictionary = { clip = &"2H_Melee_Attack_Spin", dmg = 46, hit_at = 0.42, speed = 1.05, stam = 30, heavy = true, arc = TAU }
