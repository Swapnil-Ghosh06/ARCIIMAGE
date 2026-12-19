class_name Vitals
extends RefCounted
## Health, stamina and roll invulnerability for one fighter.

const REGEN := 45.0
const DELAY := 0.45
const ROLL_COST := 22.0
const ROLL_IFRAMES := 0.42

var hp: float
var max_hp: float
var stamina := 100.0
var iframes := 0.0
var _delay := 0.0

func _init(max_health: float) -> void:
	max_hp = max_health
	hp = max_health

## Any action may start while stamina is above 1 (it can dip to 0), so presses never feel dead.
func try_spend(n: float) -> bool:
	if stamina <= 1.0:
		return false
	stamina = maxf(0.0, stamina - n)
	_delay = DELAY
	return true

## Advance timers. While guarding, stamina regenerates slowly instead.
func tick(dt: float, guarding: bool) -> void:
	iframes = maxf(0.0, iframes - dt)
	var regen_time := maxf(0.0, dt - _delay)
	_delay = maxf(0.0, _delay - dt)
	var rate := 8.0 if guarding else REGEN
	stamina = minf(100.0, stamina + rate * regen_time)

## Apply damage; returns what was applied (0 while invulnerable).
func take(dmg: float) -> int:
	if iframes > 0.0 or hp <= 0.0:
		return 0
	var d := roundi(dmg)
	hp = maxf(0.0, hp - d)
	return d

func start_roll() -> bool:
	if not try_spend(ROLL_COST):
		return false
	iframes = ROLL_IFRAMES
	return true
