extends GutTest
##
## Unit tests for FloatingDamageLabel (v0.0.17 T120-F).
##
## Two-track coverage:
##   - Static helpers (classify_tier): pure-function, no SceneTree.
##   - Instance behavior (setup, get_display): build a real label,
##     verify text/color/font_size match the configured tier.
##
## We don't try to assert tween-time behavior — Tween advances on
## SceneTree's process loop and the wallclock timing is fragile in
## CI. The float duration / distance constants are locked separately.

const LabelScript: GDScript = preload("res://scripts/ui/floating_damage_label.gd")


func _make_label() -> Node2D:
	var lbl: Node2D = LabelScript.new()
	add_child_autofree(lbl)
	return lbl


# ─── Static Tier Classification ──────────────────────────────────────


func test_classify_tier_normal_at_zero():
	assert_eq(LabelScript.classify_tier(0), 0,
		"0 damage classifies as normal tier")


func test_classify_tier_normal_at_low_amount():
	assert_eq(LabelScript.classify_tier(15), 0,
		"15 damage (small chip) is normal tier")


func test_classify_tier_normal_at_threshold():
	assert_eq(LabelScript.classify_tier(29), 0,
		"29 damage is the highest 'normal' value")


func test_classify_tier_big_at_lower_threshold():
	assert_eq(LabelScript.classify_tier(30), 1,
		"30 damage crosses into 'big' tier")


func test_classify_tier_big_at_upper_threshold():
	assert_eq(LabelScript.classify_tier(79), 1,
		"79 damage is the highest 'big' value")


func test_classify_tier_major_at_lower_threshold():
	assert_eq(LabelScript.classify_tier(80), 2,
		"80 damage crosses into 'major' tier (catapult-class hits)")


func test_classify_tier_major_at_huge_amount():
	assert_eq(LabelScript.classify_tier(500), 2,
		"500 damage stays at major tier — no overflow above")


# ─── Instance Setup ──────────────────────────────────────────────────


func test_setup_normal_tier_uses_white_small_font():
	var lbl := _make_label()
	lbl.setup(20)
	var disp: Dictionary = lbl.get_display()
	assert_eq(String(disp["text"]), "-20",
		"text formats with leading minus sign")
	var c: Color = disp["font_color"]
	# COLOR_NORMAL = (0.95, 0.95, 0.95) — near-white, all channels equal.
	assert_almost_eq(c.r, 0.95, 0.01, "normal tier red channel")
	assert_almost_eq(c.g, 0.95, 0.01, "normal tier green channel")
	assert_almost_eq(c.b, 0.95, 0.01, "normal tier blue channel")
	assert_eq(int(disp["font_size"]), 22,
		"normal tier uses small font_size 22")


func test_setup_big_tier_uses_orange_medium_font():
	var lbl := _make_label()
	lbl.setup(50)
	var disp: Dictionary = lbl.get_display()
	assert_eq(String(disp["text"]), "-50", "text reflects 50 damage")
	var c: Color = disp["font_color"]
	# COLOR_BIG = (1.00, 0.70, 0.20) — warm orange, R high G mid B low.
	assert_almost_eq(c.r, 1.00, 0.01, "big tier red is at max")
	assert_almost_eq(c.g, 0.70, 0.01, "big tier green is mid")
	assert_almost_eq(c.b, 0.20, 0.01, "big tier blue is low")
	assert_eq(int(disp["font_size"]), 28,
		"big tier uses medium font_size 28")


func test_setup_major_tier_uses_red_large_font():
	var lbl := _make_label()
	lbl.setup(120)
	var disp: Dictionary = lbl.get_display()
	assert_eq(String(disp["text"]), "-120",
		"text shows 3-digit damage value")
	var c: Color = disp["font_color"]
	# COLOR_MAJOR = (1.00, 0.20, 0.20) — alarm red, R high G/B low.
	assert_almost_eq(c.r, 1.00, 0.01, "major tier red is at max")
	assert_almost_eq(c.g, 0.20, 0.01, "major tier green is low")
	assert_almost_eq(c.b, 0.20, 0.01, "major tier blue is low")
	assert_eq(int(disp["font_size"]), 36,
		"major tier uses large font_size 36")


func test_setup_clamps_negative_amount_to_zero():
	# Defensive: a regression that fires unit_damaged with negative
	# amount (e.g. healing buff misrouted) shouldn't render "−-5".
	# Our format clamps to 0 and produces "-0" which at least signals
	# something happened without garbling the UI.
	var lbl := _make_label()
	lbl.setup(-5)
	var disp: Dictionary = lbl.get_display()
	assert_eq(String(disp["text"]), "-0",
		"negative amount clamps to 0 in the rendered text")


func test_setup_idempotent_with_repeat_call():
	# A second setup call on the same instance must replace text +
	# tier color cleanly. Tests against forgetting to reset font
	# overrides between calls.
	var lbl := _make_label()
	lbl.setup(15)        # normal tier
	lbl.setup(120)       # major tier
	var disp: Dictionary = lbl.get_display()
	assert_eq(String(disp["text"]), "-120",
		"repeat setup updates the text")
	assert_eq(int(disp["font_size"]), 36,
		"repeat setup updates the font_size to the new tier")


# ─── Constants Lock ──────────────────────────────────────────────────


func test_tunable_constants_locked():
	# Lock the float duration + distance constants so a future
	# retune is deliberate. These drive the "feel" of the popcorn
	# damage numbers — players notice if they suddenly become
	# longer-lived or float higher.
	assert_almost_eq(
		float(LabelScript.FLOAT_DURATION_S), 0.6, 0.001,
		"float lifetime = 0.6s (matches MeleeSwing's effect window)"
	)
	assert_almost_eq(
		float(LabelScript.FLOAT_DISTANCE_PX), 50.0, 0.001,
		"upward float distance is 50px"
	)
	assert_eq(int(LabelScript.TIER_NORMAL_MAX), 29,
		"normal/big threshold matches v0.0.3 unit kit damage spread")
	assert_eq(int(LabelScript.TIER_BIG_MAX), 79,
		"big/major threshold puts catapult/sorceress crits in major")


# ─── Spawn Jitter (v0.0.18 T120-G) ───────────────────────────────────


func test_jitter_x_within_horizontal_range():
	# Sample 200 jitter draws with a seeded RNG; every X must land
	# inside [-15, 15]. A regression that scaled up to e.g. ±50 would
	# scatter labels off-unit and surface here.
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in range(200):
		var off: Vector2 = LabelScript.compute_spawn_jitter(rng)
		assert_true(off.x >= -15.0 - 0.001,
			"jitter x must not exceed -15 lower bound (got %.3f)" % off.x)
		assert_true(off.x <= 15.0 + 0.001,
			"jitter x must not exceed +15 upper bound (got %.3f)" % off.x)


func test_jitter_y_only_negative_or_zero():
	# Y jitter biased to non-positive so consecutive labels never
	# start below head height.
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in range(200):
		var off: Vector2 = LabelScript.compute_spawn_jitter(rng)
		assert_true(off.y <= 0.0 + 0.001,
			"jitter y must be <= 0 (got %.3f)" % off.y)
		assert_true(off.y >= -10.0 - 0.001,
			"jitter y must not exceed -10 lower bound (got %.3f)" % off.y)


func test_jitter_seeded_rng_is_deterministic():
	# Same seed -> same sequence. Locks the determinism contract for
	# replay/recording features later (M3 demo recording can't have
	# different label positions on replay).
	var rng_a := RandomNumberGenerator.new()
	rng_a.seed = 12345
	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 12345
	for i in range(20):
		var a: Vector2 = LabelScript.compute_spawn_jitter(rng_a)
		var b: Vector2 = LabelScript.compute_spawn_jitter(rng_b)
		assert_almost_eq(a.x, b.x, 0.0001,
			"same-seed RNG must produce same x at iteration %d" % i)
		assert_almost_eq(a.y, b.y, 0.0001,
			"same-seed RNG must produce same y at iteration %d" % i)


func test_jitter_distinct_seeds_diverge():
	# Different seeds should produce different sequences with high
	# probability — guards against a regression that ignores the
	# passed RNG and falls through to the global one.
	var rng_a := RandomNumberGenerator.new()
	rng_a.seed = 1
	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 2
	var differences: int = 0
	for i in range(20):
		var a: Vector2 = LabelScript.compute_spawn_jitter(rng_a)
		var b: Vector2 = LabelScript.compute_spawn_jitter(rng_b)
		if not is_equal_approx(a.x, b.x):
			differences += 1
	assert_gt(differences, 15,
		"distinct seeds must diverge at least 75%% of samples (got %d/20)"
		% differences)


func test_jitter_null_rng_returns_in_range():
	# Production callers pass null — falls through to global randf,
	# which still must respect the bounds.
	for i in range(200):
		var off: Vector2 = LabelScript.compute_spawn_jitter(null)
		assert_true(
			off.x >= -15.0 - 0.001 and off.x <= 15.0 + 0.001,
			"null-RNG x in range (got %.3f)" % off.x
		)
		assert_true(
			off.y >= -10.0 - 0.001 and off.y <= 0.0 + 0.001,
			"null-RNG y in range (got %.3f)" % off.y
		)


func test_jitter_constants_locked():
	assert_almost_eq(
		float(LabelScript.JITTER_HORIZONTAL_PX), 15.0, 0.001,
		"horizontal jitter half-range is 15px"
	)
	assert_almost_eq(
		float(LabelScript.JITTER_VERTICAL_MAX_PX), 10.0, 0.001,
		"vertical jitter max is 10px (negative-bias only)"
	)


# ─── In-Flight Sway (v0.0.19 T120-H) ─────────────────────────────────


func test_sway_offset_zero_at_t_equals_zero_no_phase():
	# At elapsed=0 with phase=0, sin(0)=0 → no horizontal offset.
	# Locks the spawn-time anchor: a label's first frame is at its
	# base X, not displaced.
	var off: float = LabelScript.compute_sway_offset(0.0, 0.0)
	assert_almost_eq(off, 0.0, 0.001,
		"sway offset must be 0 at elapsed=0, phase=0")


func test_sway_offset_within_amplitude_bounds():
	# Sample 200 (elapsed, phase) pairs across the lifetime — every
	# offset must stay within ±SWAY_AMPLITUDE_PX (3 px).
	for i in range(200):
		var t: float = float(i) / 200.0 * 0.6  # spread over 0.6s lifetime
		var phase: float = float(i) * 0.123    # arbitrary phase walk
		var off: float = LabelScript.compute_sway_offset(t, phase)
		assert_true(
			abs(off) <= 3.0 + 0.001,
			"sway offset must stay within ±3px (got %.3f at t=%.3f)" % [off, t]
		)


func test_sway_peaks_at_quarter_period():
	# At elapsed = SWAY_PERIOD_S / 4 (= 0.1s), sin(omega * t) = sin(π/2) = 1
	# so the offset must be at +SWAY_AMPLITUDE_PX. Locks the math.
	var quarter_period: float = 0.4 / 4.0  # 0.1s
	var off: float = LabelScript.compute_sway_offset(quarter_period, 0.0)
	assert_almost_eq(off, 3.0, 0.001,
		"sway peaks at +amplitude at t=period/4 with phase=0")


func test_sway_completes_full_cycle_at_period():
	# At elapsed = SWAY_PERIOD_S (= 0.4s), sin(2π) = 0 — back to the
	# start of the next cycle.
	var off: float = LabelScript.compute_sway_offset(0.4, 0.0)
	assert_almost_eq(off, 0.0, 0.001,
		"sway returns to 0 at t=period (full cycle)")


func test_sway_phase_offset_shifts_curve():
	# Different phases at the same elapsed time produce different
	# offsets — guards against a regression that ignores the phase
	# parameter.
	#
	# Pick phases (0, π) which are antipodes — sin(x) and sin(x + π)
	# are guaranteed to differ by 2*sin(x) in magnitude regardless of
	# x. Avoid (0, π/2) because for some elapsed times those happen
	# to produce equal magnitudes (e.g. sin(π/4) == sin(3π/4)).
	var off_a: float = LabelScript.compute_sway_offset(0.05, 0.0)
	var off_b: float = LabelScript.compute_sway_offset(0.05, PI)
	assert_true(abs(off_a - off_b) > 0.5,
		"phase=0 and phase=π must produce visibly different offsets "
		+ "at the same elapsed time (got %.3f vs %.3f)" % [off_a, off_b])


func test_sway_constants_locked():
	assert_almost_eq(
		float(LabelScript.SWAY_AMPLITUDE_PX), 3.0, 0.001,
		"sway amplitude is 3px (sub-jitter range, reads as motion not displacement)"
	)
	assert_almost_eq(
		float(LabelScript.SWAY_PERIOD_S), 0.4, 0.001,
		"sway period is 0.4s (~1.5 cycles per 0.6s lifetime)"
	)
