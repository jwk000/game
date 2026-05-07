extends GutTest
##
## Unit tests for BattleScene.SQUAD_PRESETS (v0.0.10 T130).
##
## SQUAD_PRESETS is the const dict that defines the 3 official test
## battles (MINI 3v3 / STANDARD 5v5 / HERO 8v8). Tests verify:
##   - All 3 expected presets exist and have the right unit counts
##   - Each preset has a non-empty battle_label
##   - Each preset references valid .tres unit data files (no typos)
##   - friendly/enemy spawn anchors are mirrored on the X axis
##     (sanity — keeps both sides spawning equidistant from origin)
##   - Preset ids are uppercase (style consistency)
##
## We do NOT instantiate BattleScene here — these tests inspect the
## const dict directly via the BattleScene script class. That keeps
## the suite fast (no scene tree, no autoload boot for these tests).

const BattleSceneScript: GDScript = preload("res://scripts/battle/battle_scene.gd")


# ─── Existence + Counts ──────────────────────────────────────────────────────

func test_three_presets_exist():
	var presets: Dictionary = BattleSceneScript.SQUAD_PRESETS
	assert_eq(presets.size(), 3,
		"expected exactly 3 presets, got %d (%s)" % [presets.size(), presets.keys()])
	assert_true(presets.has("MINI"), "MINI preset must exist")
	assert_true(presets.has("STANDARD"), "STANDARD preset must exist")
	assert_true(presets.has("HERO"), "HERO preset must exist")


func test_mini_is_3v3():
	var p: Dictionary = BattleSceneScript.SQUAD_PRESETS["MINI"]
	assert_eq(p["friendly_squad"].size(), 3, "MINI friendly must have 3 units")
	assert_eq(p["enemy_squad"].size(), 3, "MINI enemy must have 3 units")


func test_standard_is_5v5():
	var p: Dictionary = BattleSceneScript.SQUAD_PRESETS["STANDARD"]
	assert_eq(p["friendly_squad"].size(), 5, "STANDARD friendly must have 5 units")
	assert_eq(p["enemy_squad"].size(), 5, "STANDARD enemy must have 5 units")


func test_hero_is_8v8():
	var p: Dictionary = BattleSceneScript.SQUAD_PRESETS["HERO"]
	assert_eq(p["friendly_squad"].size(), 8, "HERO friendly must have 8 units")
	assert_eq(p["enemy_squad"].size(), 8, "HERO enemy must have 8 units")


# ─── Labels ──────────────────────────────────────────────────────────────────

func test_each_preset_has_label():
	var presets: Dictionary = BattleSceneScript.SQUAD_PRESETS
	for preset_id in presets.keys():
		var label: String = String(presets[preset_id].get("battle_label", ""))
		assert_ne(label, "",
			"%s preset must have a non-empty battle_label" % preset_id)


# ─── Resource Path Validity ──────────────────────────────────────────────────

func test_all_unit_paths_exist():
	# Every data_path in every preset must point to a real .tres file.
	# Catches typos and renamed resources that other code paths might
	# tolerate via fallbacks.
	var presets: Dictionary = BattleSceneScript.SQUAD_PRESETS
	for preset_id in presets.keys():
		var p: Dictionary = presets[preset_id]
		for entry in p["friendly_squad"]:
			var path: String = String(entry["data_path"])
			assert_true(ResourceLoader.exists(path),
				"%s.friendly: missing resource %s" % [preset_id, path])
		for entry in p["enemy_squad"]:
			var path: String = String(entry["data_path"])
			assert_true(ResourceLoader.exists(path),
				"%s.enemy: missing resource %s" % [preset_id, path])


# ─── Anchor Symmetry ─────────────────────────────────────────────────────────

func test_anchors_are_x_mirrored():
	# friendly_anchor.x == -enemy_anchor.x and same y. Symmetric spawns
	# keep balance audits trivial — if a preset diverges in future
	# (e.g. attacker/defender asymmetry), we'll need to revisit the
	# rule, but the intent is clear in v0.0.10.
	var presets: Dictionary = BattleSceneScript.SQUAD_PRESETS
	for preset_id in presets.keys():
		var fa: Vector2 = presets[preset_id]["friendly_anchor"]
		var ea: Vector2 = presets[preset_id]["enemy_anchor"]
		assert_eq(fa.x, -ea.x,
			"%s anchors X must be mirrored (friendly.x=%f, enemy.x=%f)"
				% [preset_id, fa.x, ea.x])
		assert_eq(fa.y, ea.y,
			"%s anchors Y must match (friendly.y=%f, enemy.y=%f)"
				% [preset_id, fa.y, ea.y])


# ─── Style ───────────────────────────────────────────────────────────────────

func test_preset_ids_are_uppercase():
	# Convention: preset_id keys are SCREAMING_SNAKE for cheap eyeball
	# distinction from gameplay identifiers (which are usually
	# lowercase_snake). If you add a 4th preset, keep this rule.
	var presets: Dictionary = BattleSceneScript.SQUAD_PRESETS
	for preset_id in presets.keys():
		assert_eq(String(preset_id), String(preset_id).to_upper(),
			"preset id '%s' should be UPPERCASE" % preset_id)
