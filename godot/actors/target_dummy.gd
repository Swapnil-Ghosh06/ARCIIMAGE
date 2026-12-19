extends StaticBody3D
## Test-only target: records every hit it receives.

var hits: Array[int] = []
var radius := 0.5

func on_hit(dmg: int, _from: Node3D) -> void:
	hits.append(dmg)
