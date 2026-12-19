class_name Hud
extends CanvasLayer
## Fight HUD: player health and stamina (flashes when an action is refused), flasks, the boss bar with
## phase notches and the current attack (or OPENING — STRIKE during the recover window), key labels,
## and a lock-on marker over the dragon.

const GOLD := Color(0.93, 0.8, 0.55)
const EMBER := Color(1, 0.45, 0.2)
var player: Player
var dragon: Dragon
var hp_bar: ProgressBar
var hp_text: Label
var st_bar: ProgressBar
var flask_text: Label
var boss_bar: ProgressBar
var boss_lag: ProgressBar
var atk_label: Label
var marker: Label
var squad: Array = [] # [companion, hp bar, name label]
var revive_hint: Label
var vignette: ColorRect
var spell_key: Control
var _hurt := 0.0

func bind(p: Player, d: Dragon, mates: Array = []) -> void:
	player = p
	dragon = d
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	# player frame, top left
	var frame := VBoxContainer.new()
	frame.position = Vector2(28, 22)
	frame.add_theme_constant_override("separation", 5)
	root.add_child(frame)
	frame.add_child(_label("CAPTAIN  ·  KNIGHT", 17, GOLD))
	hp_bar = _bar(Color(0.72, 0.12, 0.1), Vector2(340, 16))
	frame.add_child(hp_bar)
	hp_text = _label("", 13, Color(1, 1, 1, 0.85))
	hp_bar.add_child(hp_text)
	hp_text.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	hp_text.position = Vector2(270, -2)
	st_bar = _bar(Color(0.36, 0.62, 0.26), Vector2(270, 8))
	frame.add_child(st_bar)
	flask_text = _label("", 15, Color(0.75, 1, 0.75))
	frame.add_child(flask_text)
	player.stamina_refused.connect(_flash_stamina)
	# squad frames under the player frame
	var mates_box := VBoxContainer.new()
	mates_box.position = Vector2(28, 118)
	mates_box.add_theme_constant_override("separation", 3)
	root.add_child(mates_box)
	for c in mates:
		var n := _label(c.display_name.to_upper(), 12, Color(0.85, 0.8, 0.72))
		mates_box.add_child(n)
		var b := _bar(Color(0.55, 0.16, 0.12), Vector2(200, 7))
		mates_box.add_child(b)
		squad.append([c, b, n])
	revive_hint = _label("", 18, Color(0.6, 1, 0.65))
	revive_hint.set_anchors_preset(Control.PRESET_CENTER)
	revive_hint.position = Vector2(-120, 60)
	root.add_child(revive_hint)
	# boss bar, bottom centre
	var boss := VBoxContainer.new()
	boss.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	boss.position = Vector2(-410, -150)
	boss.custom_minimum_size = Vector2(820, 0)
	root.add_child(boss)
	var row := HBoxContainer.new()
	boss.add_child(row)
	var name_l := _label("VAREKHAL, THE ASH THAT LEARNS", 19, Color(0.95, 0.88, 0.78))
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_l)
	atk_label = _label("", 15, EMBER)
	row.add_child(atk_label)
	var stack := Control.new()
	stack.custom_minimum_size = Vector2(820, 12)
	boss.add_child(stack)
	boss_lag = _bar(Color(0.95, 0.75, 0.5), Vector2(820, 12))
	stack.add_child(boss_lag)
	boss_bar = _bar(Color(0.68, 0.1, 0.06), Vector2(820, 12), true)
	stack.add_child(boss_bar)
	for f in [0.66, 0.33]:
		var notch := ColorRect.new()
		notch.color = Color(0, 0, 0, 0.8)
		notch.size = Vector2(2, 12)
		notch.position = Vector2(820 * f, 0)
		stack.add_child(notch)
	# key labels, bottom centre
	var keys := HBoxContainer.new()
	keys.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	keys.position = Vector2(-300, -84)
	keys.add_theme_constant_override("separation", 10)
	root.add_child(keys)
	for k in [["J", "Combo"], ["K", "Whirlwind"], ["R", "Ember lance"], ["Space", "Roll"], ["Q", "Guard"], ["F", "Flask"], ["Tab", "Lock on"]]:
		var kc := _key(k[0], k[1])
		keys.add_child(kc)
		if k[0] == "R":
			spell_key = kc
	marker = _label("•", 34, Color(1, 0.9, 0.75, 0.9))
	root.add_child(marker)
	vignette = ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := ShaderMaterial.new()
	sh.shader = preload("res://ui/vignette.gdshader")
	vignette.material = sh
	root.add_child(vignette)
	root.move_child(vignette, 0)

func _process(dt: float) -> void:
	if player == null:
		return
	hp_bar.value = player.vitals.hp / player.vitals.max_hp * 100.0
	hp_text.text = "%d / %d" % [ceili(player.vitals.hp), player.vitals.max_hp]
	st_bar.value = player.vitals.stamina
	flask_text.text = "Flasks  %d" % player.flasks
	if spell_key: # dim while the lance recharges
		spell_key.modulate = Color(1, 1, 1, 0.35) if player.spell_cd > 0.0 else Color(1, 0.75, 0.45)
	# red edges: a flash when hurt, a slow pulse when close to death
	_hurt = maxf(0.0, _hurt - dt * 1.6)
	var low := clampf(1.0 - player.vitals.hp / (player.vitals.max_hp * 0.3), 0.0, 1.0) if player.state != &"dead" else 0.0
	vignette.material.set_shader_parameter(&"strength", maxf(_hurt, low * (0.45 + 0.2 * sin(Time.get_ticks_msec() * 0.006))))
	for s in squad:
		var c: Companion = s[0]
		s[1].value = c.vitals.hp / c.vitals.max_hp * 100.0
		s[2].text = c.display_name.to_upper() + ("   DOWN · HOLD E NEAR THEM" if c.state == &"dead" else "")
		s[2].modulate = Color(1, 0.45, 0.4) if c.state == &"dead" else Color.WHITE
	var down := player.downed_near()
	revive_hint.visible = down != null
	if down:
		revive_hint.text = "REVIVING %s  %d%%" % [down.display_name.to_upper(), roundi(player.revive_progress * 100.0)] if player.state == &"revive" else "HOLD E TO REVIVE %s" % down.display_name.to_upper()
	var k := float(dragon.hp) / Dragon.MAX_HP * 100.0
	boss_bar.value = k
	boss_lag.value = maxf(k, boss_lag.value - dt * 25.0) if boss_lag.value > k else k
	atk_label.text = "OPENING — STRIKE" if dragon.state == &"recover" else ("STAGGERED" if dragon.state == &"stagger" else (Dragon.NAMES[dragon.atk.kind].to_upper() if dragon.atk else ""))
	var cam := get_viewport().get_camera_3d()
	marker.visible = player.lock_target != null and cam != null and not cam.is_position_behind(dragon.global_position)
	if marker.visible:
		marker.position = cam.unproject_position(dragon.global_position + Vector3(0, 5, 0)) - Vector2(10, 16)

## Red flash at the screen edges, bigger for bigger hits.
func hurt(amount: float) -> void:
	_hurt = maxf(_hurt, clampf(amount / 45.0, 0.3, 1.0))

func _flash_stamina() -> void:
	var tw := st_bar.create_tween().set_ignore_time_scale(true)
	tw.tween_property(st_bar, "modulate", Color(2.2, 0.6, 0.4), 0.08)
	tw.tween_property(st_bar, "modulate", Color.WHITE, 0.3)

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _bar(color: Color, size: Vector2, clear_bg := false) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = size
	b.size = size
	b.show_percentage = false
	b.value = 100
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.0 if clear_bg else 0.55)
	bg.border_color = Color(GOLD, 0.0 if clear_bg else 0.35)
	bg.set_border_width_all(0 if clear_bg else 1)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", bg)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

func _key(key: String, what: String) -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(88, 0)
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.06, 0.06, 0.8)
	sb.border_color = Color(GOLD, 0.4)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	p.add_theme_stylebox_override("panel", sb)
	var k := _label(key, 14, GOLD)
	k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(k)
	box.add_child(p)
	var w := _label(what, 12, Color(0.85, 0.8, 0.75))
	w.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(w)
	return box
