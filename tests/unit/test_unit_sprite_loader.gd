extends GutTest
##
## Unit tests for UnitSpriteLoader — runtime SpriteFrames builder.

# preload (rather than relying on class_name registration) so the test runs
# correctly even when Godot's global_script_class_cache hasn't been refreshed
# by an editor pass after a fresh checkout.
const Loader := preload("res://scripts/units/unit_sprite_loader.gd")
##
## What we cover:
##   - Real human race PNGs build a complete 4-anim SpriteFrames
##   - Cache hit returns the SAME instance (zero rebuild cost)
##   - Negative cache (unknown unit_id → null) is sticky
##   - Race-folder mapping (HUMAN → "human", NEUTRAL → "" rejected)
##   - Empty unit_id rejected
##   - clear_cache() actually clears
##
## What we DON'T cover here (deferred to integration / vision QA):
##   - AnimatedSprite2D playback in a running scene (covered in T113 milestone)
##   - PNG content correctness (verified by milestone_capture vision pass)
##

func before_each() -> void:
	Loader.clear_cache()


func after_each() -> void:
	Loader.clear_cache()


# ─── Real-asset smoke test ───────────────────────────────────────────────────

func test_squire_builds_full_4_animation_set() -> void:
	# h1_squire has all 10 PNGs in art/units/human/. Loader should produce
	# a SpriteFrames with idle / walk / attack / death animations.
	var sf: SpriteFrames = Loader.get_sprite_frames(
		&"h1_squire", GameEnums.Race.HUMAN)

	assert_not_null(sf, "Squire should produce a SpriteFrames (PNGs exist)")
	assert_true(sf.has_animation(&"idle"), "Should have 'idle' animation")
	assert_true(sf.has_animation(&"walk"), "Should have 'walk' animation")
	assert_true(sf.has_animation(&"attack"), "Should have 'attack' animation")
	assert_true(sf.has_animation(&"death"), "Should have 'death' animation")

	# Frame counts: idle=1, walk=4, attack=4, death=1.
	assert_eq(sf.get_frame_count(&"idle"), 1, "idle should have 1 frame")
	assert_eq(sf.get_frame_count(&"walk"), Loader.WALK_FRAMES,
		"walk should have %d frames" % Loader.WALK_FRAMES)
	assert_eq(sf.get_frame_count(&"attack"), Loader.ATTACK_FRAMES,
		"attack should have %d frames" % Loader.ATTACK_FRAMES)
	assert_eq(sf.get_frame_count(&"death"), 1, "death should have 1 frame")

	# Loop flags: idle/walk loop, attack/death don't.
	assert_true(sf.get_animation_loop(&"idle"), "idle should loop")
	assert_true(sf.get_animation_loop(&"walk"), "walk should loop")
	assert_false(sf.get_animation_loop(&"attack"), "attack should NOT loop")
	assert_false(sf.get_animation_loop(&"death"), "death should NOT loop")


func test_all_8_human_units_have_complete_sprite_sets() -> void:
	# Verifies the v0.0.2 deliverable: all 8 Iron Pact units shipped with full
	# 10-frame art. If any unit is missing a frame this test will catch it.
	var unit_ids: Array[StringName] = [
		&"h1_squire", &"h2_longbow", &"h3_field_priest", &"h4_sorceress",
		&"h5_silver_knight", &"h6_catapult", &"h7_gryphon_rider",
		&"h8_crusader_captain",
	]
	for uid in unit_ids:
		var sf: SpriteFrames = Loader.get_sprite_frames(
			uid, GameEnums.Race.HUMAN)
		assert_not_null(sf, "Unit %s should load (all 8 humans have art)" % uid)
		# Each should have full walk + attack frame counts (no fallback).
		assert_eq(sf.get_frame_count(&"walk"), Loader.WALK_FRAMES,
			"%s walk frames" % uid)
		assert_eq(sf.get_frame_count(&"attack"), Loader.ATTACK_FRAMES,
			"%s attack frames" % uid)


# ─── Cache behaviour ─────────────────────────────────────────────────────────

func test_second_call_returns_same_cached_instance() -> void:
	var sf1: SpriteFrames = Loader.get_sprite_frames(
		&"h1_squire", GameEnums.Race.HUMAN)
	var sf2: SpriteFrames = Loader.get_sprite_frames(
		&"h1_squire", GameEnums.Race.HUMAN)
	assert_same(sf1, sf2, "Cache should return the SAME SpriteFrames instance")
	assert_eq(Loader.cache_size(), 1, "One cached entry")


func test_clear_cache_actually_clears() -> void:
	Loader.get_sprite_frames(&"h1_squire", GameEnums.Race.HUMAN)
	assert_eq(Loader.cache_size(), 1)
	Loader.clear_cache()
	assert_eq(Loader.cache_size(), 0, "Cache empty after clear")


# ─── Negative paths ──────────────────────────────────────────────────────────

func test_unknown_unit_id_returns_null_and_caches_negative() -> void:
	var sf: SpriteFrames = Loader.get_sprite_frames(
		&"h99_does_not_exist", GameEnums.Race.HUMAN)
	assert_null(sf, "Missing PNGs → null")
	# Negative cached so we don't retry.
	assert_eq(Loader.cache_size(), 1, "Negative result cached")

	# Second call hits the cache, still returns null, doesn't grow cache.
	var sf2: SpriteFrames = Loader.get_sprite_frames(
		&"h99_does_not_exist", GameEnums.Race.HUMAN)
	assert_null(sf2)
	assert_eq(Loader.cache_size(), 1)


func test_neutral_race_rejected() -> void:
	# NEUTRAL has no art folder by convention; any unit_id under it returns null.
	var sf: SpriteFrames = Loader.get_sprite_frames(
		&"h1_squire", GameEnums.Race.NEUTRAL)
	assert_null(sf, "NEUTRAL race should never resolve to art folder")


func test_empty_unit_id_rejected() -> void:
	var sf: SpriteFrames = Loader.get_sprite_frames(
		&"", GameEnums.Race.HUMAN)
	assert_null(sf, "Empty unit_id should be rejected with error")


func test_out_of_range_race_index_rejected() -> void:
	# Race index 99 doesn't exist in GameEnums.Race.
	var sf: SpriteFrames = Loader.get_sprite_frames(
		&"h1_squire", 99)
	assert_null(sf, "Out-of-range race index should be rejected")
