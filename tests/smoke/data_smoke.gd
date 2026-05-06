extends SceneTree
##
## Data Smoke Test - Validates UnitData .tres files load correctly.
##
## Run with:
##   godot --headless --script res://tests/smoke/data_smoke.gd
##
## This is a pre-GUT smoke test (T012b validation).
## Real GUT tests come in tests/unit/ later.

func _init() -> void:
	print("\n=== DATA SMOKE TEST ===\n")

	var unit_paths: Array[String] = [
		"res://resources/units/human/h1_squire.tres",
		"res://resources/units/human/h2_longbow.tres",
	]

	var pass_count: int = 0
	var fail_count: int = 0

	for path in unit_paths:
		var unit: UnitData = load(path) as UnitData
		if unit == null:
			push_error("FAIL: Could not load %s" % path)
			fail_count += 1
			continue

		print("Loaded: %s" % unit)

		# Validate
		var errs: Array[String] = unit.validate()
		if not errs.is_empty():
			push_error("FAIL: %s validation errors: %s" % [path, errs])
			fail_count += 1
			continue

		# Compute DPS sanity check
		var dps: float = unit.get_dps()
		print("  DPS = %.2f (base_damage=%d / interval=%.1fs)" % [dps, unit.base_damage, unit.attack_interval])

		# Test damage calc against itself
		var dmg: int = unit.compute_damage_to(unit.armor_type, unit.armor_value)
		print("  Self-damage roll: %d (vs own armor)" % dmg)

		pass_count += 1

	# Test attack/armor matrix specifically
	print("\n--- Damage Type Matrix Tests ---")

	# PIERCING (longbow) vs LIGHT (sorceress) should be 200%
	var mult_pl: float = GameEnums.get_damage_multiplier(
		GameEnums.AttackType.PIERCING, GameEnums.ArmorType.LIGHT)
	if absf(mult_pl - 2.0) > 0.001:
		push_error("FAIL: PIERCING vs LIGHT should be 2.0, got %f" % mult_pl)
		fail_count += 1
	else:
		print("PASS: PIERCING vs LIGHT = %.2f (expected 2.00)" % mult_pl)
		pass_count += 1

	# NORMAL (squire) vs MEDIUM (archer) should be 150%
	var mult_nm: float = GameEnums.get_damage_multiplier(
		GameEnums.AttackType.NORMAL, GameEnums.ArmorType.MEDIUM)
	if absf(mult_nm - 1.5) > 0.001:
		push_error("FAIL: NORMAL vs MEDIUM should be 1.5, got %f" % mult_nm)
		fail_count += 1
	else:
		print("PASS: NORMAL vs MEDIUM = %.2f (expected 1.50)" % mult_nm)
		pass_count += 1

	# Armor reduction: 5 armor ≈ 23.1%
	var red5: float = GameEnums.get_armor_reduction(5)
	if absf(red5 - 0.2308) > 0.001:
		push_error("FAIL: armor=5 reduction should be 0.231, got %f" % red5)
		fail_count += 1
	else:
		print("PASS: armor=5 reduction = %.3f (expected 0.231)" % red5)
		pass_count += 1

	# Armor 0 = 0
	var red0: float = GameEnums.get_armor_reduction(0)
	if red0 != 0.0:
		push_error("FAIL: armor=0 should give 0 reduction, got %f" % red0)
		fail_count += 1
	else:
		print("PASS: armor=0 reduction = 0.0")
		pass_count += 1

	# ─── Summary ───
	print("\n=== RESULTS ===")
	print("PASSED: %d" % pass_count)
	print("FAILED: %d" % fail_count)

	if fail_count > 0:
		print("\n[SMOKE TEST FAILED]")
		quit(1)
	else:
		print("\n[SMOKE TEST OK]")
		quit(0)
