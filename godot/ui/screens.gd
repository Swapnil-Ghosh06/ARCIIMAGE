class_name Screens
extends CanvasLayer
## Full-screen menus: title, pause (sensitivity, invert), fallen, victory.

signal begin_pressed
signal resume_pressed
signal retry_pressed
signal settings_changed(sens: float, invert: bool)

const GOLD := Color(0.93, 0.8, 0.55)
var pages := {}
var sens := 1.0
var invert := false

func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	pages[&"title"] = _page("CINIS DISCENS", "Varekhal, the ash that learns",
		"Stand against a dragon that studies how you fight.\nJ combo · K whirlwind · Space roll · Q guard · F flask · Tab lock on\nTwo-finger swipe or arrow keys turn the camera.",
		[["Begin the hunt", begin_pressed]])
	pages[&"paused"] = _page("PAUSED", "", "", [["Resume", resume_pressed], ["Restart the fight", retry_pressed]], true)
	pages[&"fallen"] = _page("FALLEN", "Varekhal remembers.", "", [["Rise again", retry_pressed]])
	pages[&"victory"] = _page("VAREKHAL FALLS", "The ash settles.", "", [["Fight again", retry_pressed]])

func show_screen(s: StringName) -> void:
	for k in pages:
		pages[k].visible = k == s
	if pages.has(s):
		var b: Array = pages[s].find_children("*", "Button", true, false)
		if b:
			b[0].grab_focus.call_deferred()

func _page(title: String, sub: String, body: String, buttons: Array, settings := false) -> Control:
	var page := ColorRect.new()
	page.color = Color(0.02, 0.012, 0.012, 0.78)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(page)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	col.position = Vector2(110, -190)
	col.add_theme_constant_override("separation", 14)
	page.add_child(col)
	col.add_child(_label(title, 72, Color(0.98, 0.92, 0.82)))
	if sub:
		col.add_child(_label(sub.to_upper(), 20, GOLD))
	if body:
		var b := _label(body, 16, Color(0.85, 0.8, 0.76))
		col.add_child(b)
	if settings:
		col.add_child(_label("Camera sensitivity", 14, GOLD))
		var s := HSlider.new()
		s.min_value = 0.3
		s.max_value = 2.5
		s.step = 0.05
		s.value = sens
		s.custom_minimum_size = Vector2(260, 20)
		s.value_changed.connect(func(v): sens = v; settings_changed.emit(sens, invert))
		col.add_child(s)
		var c := CheckBox.new()
		c.text = "Invert camera Y"
		c.toggled.connect(func(on): invert = on; settings_changed.emit(sens, invert))
		col.add_child(c)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	for spec in buttons:
		var btn := Button.new()
		btn.text = "  %s  " % spec[0].to_upper()
		btn.add_theme_font_size_override("font_size", 17)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.45, 0.1, 0.05)
		sb.border_color = Color(1, 0.5, 0.25, 0.7)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		sb.content_margin_top = 10
		sb.content_margin_bottom = 10
		btn.add_theme_stylebox_override("normal", sb)
		var hover := sb.duplicate()
		hover.bg_color = Color(0.62, 0.16, 0.06)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_stylebox_override("focus", hover)
		var sig: Signal = spec[1]
		btn.pressed.connect(func(): sig.emit())
		row.add_child(btn)
	page.visible = false
	return page

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 4)
	return l
