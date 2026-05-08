extends GutTest
##
## Unit tests for BuildingData resource (T200 M2 extensions).
##
## Covers:
##   - new fields default values (slot_id, max_instances, unlock_at_hold_level,
##     requires_hold_level_per_level)
##   - get_required_hold_level_at() with and without per-level override
##   - validate() catches misconfiguration
##   - existing helpers still work
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3.1


func _make_minimal() -> BuildingData:
	var bd: BuildingData = BuildingData.new()
	bd.building_id = &"test_hut"
	bd.display_name = "Test Hut"
	bd.max_level = 1
	bd.cost_gold_per_level = PackedInt32Array([100])
	bd.cost_wood_per_level = PackedInt32Array([50])
	bd.build_time_sec_per_level = PackedFloat32Array([60.0])
	return bd


# ─── New M2 field defaults ──────────────────────────────────────────────────

func test_new_fields_have_sensible_defaults() -> void:
	var bd: BuildingData = _make_minimal()
	assert_eq(bd.unlock_at_hold_level, 1, "unlock_at_hold_level defaults to 1")
	assert_eq(bd.max_instances, 1, "max_instances defaults to 1 (unique)")
	assert_eq(bd.slot_id, &"utility", "slot_id defaults to 'utility'")
	assert_true(bd.requires_hold_level_per_level.is_empty(),
		"requires_hold_level_per_level is empty by default (falls back to scalar)")


# ─── get_required_hold_level_at ─────────────────────────────────────────────

func test_required_hold_level_falls_back_to_scalar_when_array_empty() -> void:
	var bd: BuildingData = _make_minimal()
	bd.requires_hold_level = 3
	bd.requires_hold_level_per_level = PackedInt32Array()
	assert_eq(bd.get_required_hold_level_at(1), 3)
	assert_eq(bd.get_required_hold_level_at(5), 3,
		"out-of-range still returns scalar fallback")


func test_required_hold_level_uses_per_level_override_when_present() -> void:
	var bd: BuildingData = _make_minimal()
	bd.max_level = 3
	bd.cost_gold_per_level = PackedInt32Array([100, 200, 400])
	bd.cost_wood_per_level = PackedInt32Array([50, 100, 200])
	bd.build_time_sec_per_level = PackedFloat32Array([60.0, 120.0, 240.0])
	bd.requires_hold_level = 1
	bd.requires_hold_level_per_level = PackedInt32Array([1, 2, 4])
	assert_eq(bd.get_required_hold_level_at(1), 1)
	assert_eq(bd.get_required_hold_level_at(2), 2)
	assert_eq(bd.get_required_hold_level_at(3), 4)


func test_required_hold_level_clamps_out_of_range_to_last_index() -> void:
	var bd: BuildingData = _make_minimal()
	bd.requires_hold_level_per_level = PackedInt32Array([1, 3])
	assert_eq(bd.get_required_hold_level_at(99), 3,
		"levels beyond array length clamp to last valid entry")
	assert_eq(bd.get_required_hold_level_at(0), 1,
		"level 0 clamps to first entry")


# ─── max_instances semantics ────────────────────────────────────────────────

func test_max_instances_can_be_repeatable() -> void:
	var bd: BuildingData = _make_minimal()
	bd.max_instances = 4
	assert_eq(bd.max_instances, 4)


func test_max_instances_zero_means_unlimited() -> void:
	var bd: BuildingData = _make_minimal()
	bd.max_instances = 0
	assert_eq(bd.max_instances, 0,
		"0 is the documented sentinel for 'unlimited' (v1.5+ towers)")


# ─── validate() ─────────────────────────────────────────────────────────────

func test_validate_passes_on_well_formed_minimal() -> void:
	var bd: BuildingData = _make_minimal()
	var errs: Array[String] = bd.validate()
	assert_true(errs.is_empty(),
		"minimal BuildingData should validate clean, got: %s" % str(errs))


func test_validate_flags_missing_cost_arrays_for_higher_levels() -> void:
	var bd: BuildingData = _make_minimal()
	bd.max_level = 3
	# costs only have 1 entry - should error
	var errs: Array[String] = bd.validate()
	assert_gt(errs.size(), 0, "expected validation errors")
	var combined: String = "\n".join(errs)
	assert_string_contains(combined, "cost_gold_per_level")
	assert_string_contains(combined, "cost_wood_per_level")
	assert_string_contains(combined, "build_time_sec_per_level")


func test_validate_flags_negative_max_instances() -> void:
	var bd: BuildingData = _make_minimal()
	bd.max_instances = -1
	var errs: Array[String] = bd.validate()
	var combined: String = "\n".join(errs)
	assert_string_contains(combined, "max_instances")


func test_validate_flags_invalid_unlock_at_hold_level() -> void:
	var bd: BuildingData = _make_minimal()
	bd.unlock_at_hold_level = 0
	var errs: Array[String] = bd.validate()
	var combined: String = "\n".join(errs)
	assert_string_contains(combined, "unlock_at_hold_level")


func test_validate_flags_undersized_per_level_hold_array() -> void:
	var bd: BuildingData = _make_minimal()
	bd.max_level = 3
	bd.cost_gold_per_level = PackedInt32Array([100, 200, 400])
	bd.cost_wood_per_level = PackedInt32Array([50, 100, 200])
	bd.build_time_sec_per_level = PackedFloat32Array([60.0, 120.0, 240.0])
	# Per-level set but only has 2 entries for max_level=3
	bd.requires_hold_level_per_level = PackedInt32Array([1, 2])
	var errs: Array[String] = bd.validate()
	var combined: String = "\n".join(errs)
	assert_string_contains(combined, "requires_hold_level_per_level")


# ─── _to_string format ──────────────────────────────────────────────────────

func test_to_string_includes_new_fields() -> void:
	var bd: BuildingData = _make_minimal()
	bd.max_instances = 3
	bd.slot_id = &"production"
	var s: String = str(bd)
	assert_string_contains(s, "max_inst=3")
	assert_string_contains(s, "slot=production")
