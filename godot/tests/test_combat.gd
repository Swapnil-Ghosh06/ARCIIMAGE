extends RefCounted
## Combat rules with no scenes: input buffer, stamina and i-frames, one hit per swing, attack values.

func test_buffer_expires() -> void:
	var b := InputBuffer.new()
	b.press(&"attack_light", 0.0)
	T.ok(not b.consume(&"attack_light", 0.31), "a press older than 0.3 s is dropped")

func test_buffer_fresh() -> void:
	var b := InputBuffer.new()
	b.press(&"attack_light", 0.0)
	T.ok(b.consume(&"attack_light", 0.2), "fresh press is used")
	T.ok(not b.consume(&"attack_light", 0.2), "a press is used only once")

func test_buffer_refused_press_not_replayed() -> void:
	var b := InputBuffer.new()
	b.press(&"roll", 0.0)
	T.ok(b.consume(&"roll", 0.1), "first consume takes it")
	T.ok(not b.consume(&"roll", 0.15), "nothing left to replay later")

func test_stamina_allows_while_above_one() -> void:
	var v := Vitals.new(160.0)
	v.stamina = 5.0
	T.ok(v.try_spend(9.0), "an action may start while stamina > 1")
	T.near(v.stamina, 0.0, 0.001, "stamina floors at 0")
	T.ok(not v.try_spend(9.0), "refused at 0")

func test_regen_after_delay() -> void:
	var v := Vitals.new(160.0)
	v.try_spend(30.0)
	var after := v.stamina
	v.tick(0.4, false)
	T.near(v.stamina, after, 0.001, "no regen during the 0.45 s delay")
	v.tick(0.1, false)
	T.near(v.stamina, after + 45.0 * 0.05, 0.01, "regen 45/s only for the time past the delay")

func test_iframes_block_ticks() -> void:
	var v := Vitals.new(160.0)
	T.ok(v.start_roll(), "roll starts")
	for i in 4:
		v.tick(0.1, false)
		T.eq(v.take(7.0), 0, "tick at %.1f s is dodged" % ((i + 1) * 0.1))
	v.tick(0.05, false)
	T.eq(v.take(7.0), 7, "tick at 0.45 s lands")

func test_hit_once_per_swing_multiple_shapes() -> void:
	var s := Swing.new()
	s.begin(Attacks.LIGHT[0])
	T.ok(s.register_hit(42), "first contact counts")
	T.ok(not s.register_hit(42), "second shape of the same target does not")
	s.begin(Attacks.LIGHT[1])
	T.ok(s.register_hit(42), "a new swing can hit again")

func test_swing_active_window() -> void:
	var s := Swing.new()
	s.begin(Attacks.LIGHT[0])
	T.ok(not s.is_active(0.35), "before hit_at")
	T.ok(s.is_active(0.36), "at hit_at")
	T.ok(s.is_active(0.47), "inside the 0.12 window")
	T.ok(not s.is_active(0.49), "after the window")

func test_light_values() -> void:
	T.eq(Attacks.LIGHT[2].dmg, 36, "third hit damage")
	T.near(Attacks.LIGHT[2].hit_at, 0.44, 0.0001, "third hit timing")
	T.eq(Attacks.HEAVY.stam, 30, "whirlwind stamina")
