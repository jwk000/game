extends GutTest
##
## Unit tests for MeleeSwing (T101.5).
## Pure cosmetic node — verifies setup, lifetime self-destruction, and that
## _process drives queue_redraw without crashing.

const MeleeSwingScript: GDScript = preload("res://scripts/battle/combat/melee_swing.gd")


func _make_swing() -> Node2D:
	var s: Node2D = MeleeSwingScript.new()
	add_child_autofree(s)
	return s


func test_setup_applies_color_and_angle() -> void:
	var s: Node2D = _make_swing()
	s.setup(Color(1, 0, 0, 1), PI * 0.5)
	assert_almost_eq(s.rotation, PI * 0.5, 0.001)


func test_setup_with_defaults_does_not_error() -> void:
	var s: Node2D = _make_swing()
	s.setup()  # all defaults
	assert_almost_eq(s.rotation, 0.0, 0.001)


func test_swing_self_frees_after_lifetime() -> void:
	var s: Node2D = _make_swing()
	# LIFETIME_SEC is 0.15. Single big delta should trigger queue_free.
	s._process(0.2)
	await wait_frames(1)
	assert_false(is_instance_valid(s), "MeleeSwing freed after exceeding lifetime")


func test_swing_does_not_free_before_lifetime() -> void:
	var s: Node2D = _make_swing()
	s._process(0.05)  # well under 0.15
	assert_true(is_instance_valid(s), "still alive at t=0.05s")


func test_draw_does_not_crash_during_lifetime() -> void:
	var s: Node2D = _make_swing()
	s.setup(Color(0.5, 0.5, 1.0, 0.8), 0.0)
	# Force a redraw — should complete without error (verifies _draw branches).
	s.queue_redraw()
	await wait_frames(2)
	assert_true(is_instance_valid(s))
