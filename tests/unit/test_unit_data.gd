extends GutTest
##
## Unit tests for UnitData (T012 framework validation).
## Run: godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests/unit -gexit


# ─── Damage Type Matrix (4×4) ────────────────────────────────────────────────

func test_damage_matrix_normal_vs_medium_is_1_5() -> void:
	var m: float = GameEnums.get_damage_multiplier(
		GameEnums.AttackType.NORMAL, GameEnums.ArmorType.MEDIUM)
	assert_almost_eq(m, 1.5, 0.001, "Normal vs Medium should be 150%%")


func test_damage_matrix_piercing_vs_light_is_2_0() -> void:
	var m: float = GameEnums.get_damage_multiplier(
		GameEnums.AttackType.PIERCING, GameEnums.ArmorType.LIGHT)
	assert_almost_eq(m, 2.0, 0.001, "Piercing vs Light should be 200%%")


func test_damage_matrix_magic_vs_heavy_is_2_0() -> void:
	var m: float = GameEnums.get_damage_multiplier(
		GameEnums.AttackType.MAGIC, GameEnums.ArmorType.HEAVY)
	assert_almost_eq(m, 2.0, 0.001, "Magic vs Heavy should be 200%%")


func test_damage_matrix_siege_vs_fortified_is_1_5() -> void:
	var m: float = GameEnums.get_damage_multiplier(
		GameEnums.AttackType.SIEGE, GameEnums.ArmorType.FORTIFIED)
	assert_almost_eq(m, 1.5, 0.001, "Siege vs Fortified should be 150%%")


func test_damage_matrix_piercing_vs_fortified_is_0_35() -> void:
	# Worst-case: archer attacking a building.
	var m: float = GameEnums.get_damage_multiplier(
		GameEnums.AttackType.PIERCING, GameEnums.ArmorType.FORTIFIED)
	assert_almost_eq(m, 0.35, 0.001, "Piercing vs Fortified should be 35%%")


# ─── Armor Reduction Formula ─────────────────────────────────────────────────

func test_armor_zero_gives_zero_reduction() -> void:
	assert_eq(GameEnums.get_armor_reduction(0), 0.0, "0 armor = 0%% reduction")


func test_armor_5_gives_23_pct_reduction() -> void:
	# (5*0.06)/(1+5*0.06) = 0.3/1.3 = 0.2308
	assert_almost_eq(GameEnums.get_armor_reduction(5), 0.2308, 0.001)


func test_armor_10_gives_37_5_pct_reduction() -> void:
	# (10*0.06)/(1+10*0.06) = 0.6/1.6 = 0.375
	assert_almost_eq(GameEnums.get_armor_reduction(10), 0.375, 0.001)


func test_armor_15_gives_47_4_pct_reduction() -> void:
	# Cap per GDD §3.1.4
	assert_almost_eq(GameEnums.get_armor_reduction(15), 0.4737, 0.001)


# ─── UnitData .tres Loading ──────────────────────────────────────────────────

# Canonical roster from GDD §3.4. Each row encodes the contract that .tres files
# must honour. If you change a number here without updating the GDD, you've broken
# the design contract.
const HUMAN_ROSTER: Array = [
	# {id, path, hp, dps, armor_type, armor_value, attack_type, range, pop, gold, wood, role}
	{
		"id": &"h1_squire", "path": "res://resources/units/human/h1_squire.tres",
		"hp": 220, "dps": 12.0, "armor_type": GameEnums.ArmorType.HEAVY, "armor": 4,
		"attack_type": GameEnums.AttackType.NORMAL, "range": 1, "pop": 2,
		"gold": 60, "wood": 15, "role": GameEnums.UnitRole.MAIN_MELEE,
		"move_type": GameEnums.MoveType.GROUND,
	},
	{
		"id": &"h2_longbow", "path": "res://resources/units/human/h2_longbow.tres",
		"hp": 130, "dps": 14.0, "armor_type": GameEnums.ArmorType.MEDIUM, "armor": 0,
		"attack_type": GameEnums.AttackType.PIERCING, "range": 6, "pop": 2,
		"gold": 80, "wood": 30, "role": GameEnums.UnitRole.MAIN_RANGED,
		"move_type": GameEnums.MoveType.GROUND,
	},
	{
		"id": &"h3_field_priest", "path": "res://resources/units/human/h3_field_priest.tres",
		"hp": 110, "dps": 8.0, "armor_type": GameEnums.ArmorType.LIGHT, "armor": 0,
		"attack_type": GameEnums.AttackType.MAGIC, "range": 4, "pop": 2,
		"gold": 100, "wood": 50, "role": GameEnums.UnitRole.SUPPORT_HEAL,
		"move_type": GameEnums.MoveType.GROUND,
	},
	{
		"id": &"h4_sorceress", "path": "res://resources/units/human/h4_sorceress.tres",
		"hp": 100, "dps": 16.0, "armor_type": GameEnums.ArmorType.LIGHT, "armor": 0,
		"attack_type": GameEnums.AttackType.MAGIC, "range": 5, "pop": 2,
		"gold": 120, "wood": 40, "role": GameEnums.UnitRole.SUPPORT_CASTER,
		"move_type": GameEnums.MoveType.GROUND,
	},
	{
		"id": &"h5_silver_knight", "path": "res://resources/units/human/h5_silver_knight.tres",
		"hp": 360, "dps": 22.0, "armor_type": GameEnums.ArmorType.HEAVY, "armor": 6,
		"attack_type": GameEnums.AttackType.NORMAL, "range": 1, "pop": 4,
		"gold": 200, "wood": 60, "role": GameEnums.UnitRole.ELITE_HEAVY,
		"move_type": GameEnums.MoveType.GROUND,
	},
	{
		"id": &"h6_catapult", "path": "res://resources/units/human/h6_catapult.tres",
		"hp": 200, "dps": 50.0, "armor_type": GameEnums.ArmorType.MEDIUM, "armor": 0,
		"attack_type": GameEnums.AttackType.SIEGE, "range": 8, "pop": 4,
		"gold": 220, "wood": 120, "role": GameEnums.UnitRole.SIEGE,
		"move_type": GameEnums.MoveType.GROUND,
	},
	{
		"id": &"h7_gryphon_rider", "path": "res://resources/units/human/h7_gryphon_rider.tres",
		"hp": 240, "dps": 18.0, "armor_type": GameEnums.ArmorType.HEAVY, "armor": 2,
		"attack_type": GameEnums.AttackType.MAGIC, "range": 4, "pop": 4,
		"gold": 250, "wood": 150, "role": GameEnums.UnitRole.FLYER,
		"move_type": GameEnums.MoveType.FLYING,
	},
	{
		"id": &"h8_crusader_captain", "path": "res://resources/units/human/h8_crusader_captain.tres",
		"hp": 500, "dps": 28.0, "armor_type": GameEnums.ArmorType.HEAVY, "armor": 8,
		"attack_type": GameEnums.AttackType.NORMAL, "range": 1, "pop": 6,
		"gold": 400, "wood": 200, "role": GameEnums.UnitRole.ULTIMATE,
		"move_type": GameEnums.MoveType.GROUND,
	},
]


func test_all_human_units_load() -> void:
	# Defensive: every .tres must load. If this fails, ResourceLoader broke or
	# the file is missing/typo'd.
	for spec in HUMAN_ROSTER:
		var u: UnitData = load(spec["path"]) as UnitData
		assert_not_null(u, "Failed to load: %s" % spec["path"])
		assert_eq(u.unit_id, spec["id"], "unit_id mismatch in %s" % spec["path"])


func test_all_human_units_match_gdd_stats() -> void:
	# Every documented stat must match GDD §3.4. If the GDD changes, update
	# HUMAN_ROSTER above first, then update the .tres file.
	for spec in HUMAN_ROSTER:
		var u: UnitData = load(spec["path"]) as UnitData
		var tag: String = String(spec["id"])
		assert_eq(u.race, GameEnums.Race.HUMAN, "%s race" % tag)
		assert_eq(u.max_hp, spec["hp"], "%s max_hp" % tag)
		assert_eq(u.armor_type, spec["armor_type"], "%s armor_type" % tag)
		assert_eq(u.armor_value, spec["armor"], "%s armor_value" % tag)
		assert_eq(u.attack_type, spec["attack_type"], "%s attack_type" % tag)
		assert_eq(u.attack_range, spec["range"], "%s attack_range" % tag)
		assert_eq(u.population_cost, spec["pop"], "%s pop" % tag)
		assert_eq(u.cost_gold, spec["gold"], "%s gold" % tag)
		assert_eq(u.cost_wood, spec["wood"], "%s wood" % tag)
		assert_eq(u.role, spec["role"], "%s role" % tag)
		assert_eq(u.move_type, spec["move_type"], "%s move_type" % tag)
		# DPS = base_damage / attack_interval. Allow small float drift.
		assert_almost_eq(
			u.get_dps(), spec["dps"], 0.51,  # ±0.5 DPS rounding tolerance
			"%s DPS: expected %.1f got %.2f (dmg=%d / int=%.2f)" % [
				tag, spec["dps"], u.get_dps(), u.base_damage, u.attack_interval]
		)


func test_all_human_units_pass_validation() -> void:
	# UnitData.validate() must return [] for shipped data files.
	for spec in HUMAN_ROSTER:
		var u: UnitData = load(spec["path"]) as UnitData
		var errs: Array[String] = u.validate()
		assert_eq(errs.size(), 0,
			"%s validation errors: %s" % [String(spec["id"]), str(errs)])


func test_gryphon_is_flying() -> void:
	# Sanity: only Gryphon should be flying in the human roster.
	var gryphon: UnitData = load("res://resources/units/human/h7_gryphon_rider.tres") as UnitData
	assert_eq(gryphon.move_type, GameEnums.MoveType.FLYING, "Gryphon must fly")


func test_catapult_has_splash() -> void:
	# Sanity: only Catapult should have splash damage in this roster.
	var cat: UnitData = load("res://resources/units/human/h6_catapult.tres") as UnitData
	assert_gt(cat.splash_radius, 0.0, "Catapult must have splash_radius > 0")


# ─── DPS Calculation ─────────────────────────────────────────────────────────

func test_unit_data_dps_calculation() -> void:
	var u: UnitData = UnitData.new()
	u.base_damage = 18
	u.attack_interval = 1.5
	# Expected DPS = 18 / 1.5 = 12.0
	assert_almost_eq(u.get_dps(), 12.0, 0.01)


func test_zero_attack_interval_returns_zero_dps() -> void:
	var u: UnitData = UnitData.new()
	u.base_damage = 100
	u.attack_interval = 0.0
	assert_eq(u.get_dps(), 0.0, "Defensive: avoid div-by-zero")


# ─── Validation ──────────────────────────────────────────────────────────────

func test_default_unit_data_has_validation_errors() -> void:
	# Default unit_id is empty → should fail validation.
	var u: UnitData = UnitData.new()
	var errs: Array[String] = u.validate()
	assert_gt(errs.size(), 0, "Default UnitData should have at least 1 validation error")


func test_squire_passes_validation() -> void:
	var squire: UnitData = load("res://resources/units/human/h1_squire.tres") as UnitData
	var errs: Array[String] = squire.validate()
	# Note: don't %s-interpolate errs in the assert message - Godot's printf
	# interprets the array's own % chars. Just convert to plain str().
	assert_eq(errs.size(), 0, "h1_squire.tres should pass validation, got: " + str(errs))


# ─── Damage Computation Integration ──────────────────────────────────────────

func test_squire_vs_longbow_damage_in_range() -> void:
	# Squire (Normal 18 dmg) attacks Longbow (Medium 0 armor).
	# Type: Normal vs Medium = 1.5x. Armor: 0 = 0% reduction.
	# Expected: 18 * 1.5 * 1.0 = 27 ± 10% variance → range [25, 30].
	var squire: UnitData = load("res://resources/units/human/h1_squire.tres") as UnitData
	var longbow: UnitData = load("res://resources/units/human/h2_longbow.tres") as UnitData

	# Run 100 trials and check the average is in expected band.
	var total: int = 0
	const TRIALS: int = 100
	for i in TRIALS:
		total += squire.compute_damage_to(longbow.armor_type, longbow.armor_value)
	var avg: float = float(total) / float(TRIALS)
	# Expected mean: 18 * 1.5 = 27. Allow ±10% tolerance.
	assert_between(avg, 24.0, 30.0,
		"Squire vs Longbow average damage should be ~27, got %.2f" % avg)
