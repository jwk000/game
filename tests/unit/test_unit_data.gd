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

func test_squire_tres_loads_with_correct_stats() -> void:
	var squire: UnitData = load("res://resources/units/human/h1_squire.tres") as UnitData
	assert_not_null(squire, "Squire .tres should load")
	assert_eq(squire.unit_id, &"h1_squire")
	assert_eq(squire.race, GameEnums.Race.HUMAN)
	assert_eq(squire.max_hp, 220)
	assert_eq(squire.armor_type, GameEnums.ArmorType.HEAVY)
	assert_eq(squire.armor_value, 4)
	assert_eq(squire.attack_type, GameEnums.AttackType.NORMAL)
	assert_eq(squire.attack_range, 1)
	assert_eq(squire.population_cost, 2)


func test_longbow_tres_loads_with_correct_stats() -> void:
	var bow: UnitData = load("res://resources/units/human/h2_longbow.tres") as UnitData
	assert_not_null(bow, "Longbow .tres should load")
	assert_eq(bow.unit_id, &"h2_longbow")
	assert_eq(bow.race, GameEnums.Race.HUMAN)
	assert_eq(bow.max_hp, 130)
	assert_eq(bow.attack_type, GameEnums.AttackType.PIERCING)
	assert_eq(bow.attack_range, 6)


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
