extends GutTest
##
## Unit tests for AbilityRegistry — per-unit ability collection.
## Covers add/remove/lookup, bulk-load from UnitData, tick propagation,
## try_cast convenience, error paths.
##
## Reference: scripts/abilities/ability_registry.gd
##

const FakeUnitScript := preload("res://tests/unit/helpers/fake_unit.gd")
const FakeAbilityScript := preload("res://tests/unit/helpers/fake_ability.gd")


func _make_owner() -> Node:
	var u: Node = FakeUnitScript.new()
	u.faction = 1
	u.data = FakeUnitScript.make_data()
	u.data.max_mp = 100
	u.current_mp = 100
	add_child_autofree(u)
	return u


# ─── Tests: empty / construction ─────────────────────────────────────────────

func test_default_state() -> void:
	var reg := AbilityRegistry.new()
	assert_eq(reg.size(), 0)
	assert_null(reg.owner_unit)
	assert_eq(reg.get_all_abilities().size(), 0)


func test_constructor_stores_owner() -> void:
	var owner := _make_owner()
	var reg := AbilityRegistry.new(owner)
	assert_eq(reg.owner_unit, owner)


# ─── Tests: add / remove / lookup ────────────────────────────────────────────

func test_add_ability_creates_instance() -> void:
	var owner := _make_owner()
	var reg := AbilityRegistry.new(owner)
	var data: AbilityData = FakeAbilityScript.make_ability("zap", 30, 5.0)

	var inst := reg.add_ability(data)
	assert_not_null(inst)
	assert_eq(reg.size(), 1)
	assert_eq(inst.caster, owner, "instance bound to owner")
	assert_true(reg.has_ability(&"zap"))


func test_add_ability_rejects_null() -> void:
	var reg := AbilityRegistry.new()
	var inst := reg.add_ability(null)
	assert_null(inst)
	assert_eq(reg.size(), 0)
	assert_push_error("p_data is null")


func test_add_ability_rejects_empty_id() -> void:
	var reg := AbilityRegistry.new()
	var data: AbilityData = AbilityData.new()
	# ability_id stays as &"" (default)
	var inst := reg.add_ability(data)
	assert_null(inst)
	assert_push_error("ability_id is empty")


func test_add_ability_replaces_existing() -> void:
	var owner := _make_owner()
	var reg := AbilityRegistry.new(owner)
	var d1: AbilityData = FakeAbilityScript.make_ability("zap", 30, 5.0)
	var d2: AbilityData = FakeAbilityScript.make_ability("zap", 50, 10.0)  # same id

	reg.add_ability(d1)
	var inst2 := reg.add_ability(d2)
	assert_eq(reg.size(), 1, "still only 1 entry")
	assert_eq(reg.get_ability(&"zap"), inst2, "newer instance replaces older")


func test_remove_ability() -> void:
	var owner := _make_owner()
	var reg := AbilityRegistry.new(owner)
	var data: AbilityData = FakeAbilityScript.make_ability("zap", 0, 5.0)
	reg.add_ability(data)

	assert_true(reg.remove_ability(&"zap"))
	assert_false(reg.has_ability(&"zap"))
	assert_eq(reg.size(), 0)


func test_remove_returns_false_when_missing() -> void:
	var reg := AbilityRegistry.new()
	assert_false(reg.remove_ability(&"nonexistent"))


# ─── Tests: bulk-load from UnitData ──────────────────────────────────────────

func test_load_from_unit_data_loads_all() -> void:
	var owner := _make_owner()
	var reg := AbilityRegistry.new(owner)

	var ud := UnitData.new()
	ud.abilities = [
		FakeAbilityScript.make_ability("a1", 0, 5.0),
		FakeAbilityScript.make_ability("a2", 30, 10.0),
		FakeAbilityScript.make_ability("a3", 50, 15.0),
	]

	var loaded := reg.load_from_unit_data(ud)
	assert_eq(loaded, 3)
	assert_eq(reg.size(), 3)
	assert_true(reg.has_ability(&"a1"))
	assert_true(reg.has_ability(&"a2"))
	assert_true(reg.has_ability(&"a3"))


func test_load_from_unit_data_skips_null_entries() -> void:
	var reg := AbilityRegistry.new(_make_owner())
	var ud := UnitData.new()
	ud.abilities = [
		FakeAbilityScript.make_ability("a1", 0, 5.0),
		null,
		FakeAbilityScript.make_ability("a2", 0, 5.0),
	]
	var loaded := reg.load_from_unit_data(ud)
	assert_eq(loaded, 2, "null entry skipped")


func test_load_from_unit_data_handles_null_unit_data() -> void:
	var reg := AbilityRegistry.new()
	var loaded := reg.load_from_unit_data(null)
	assert_eq(loaded, 0)


# ─── Tests: tick propagates to instances ─────────────────────────────────────

func test_tick_decrements_all_cooldowns() -> void:
	var owner := _make_owner()
	var reg := AbilityRegistry.new(owner)

	var i1 := reg.add_ability(FakeAbilityScript.make_ability("a1", 0, 6.0))
	var i2 := reg.add_ability(FakeAbilityScript.make_ability("a2", 0, 10.0))

	i1.start_cooldown()
	i2.start_cooldown()

	reg.tick(2.5)

	assert_eq(i1.cooldown_remaining, 3.5, "a1: 6 - 2.5")
	assert_eq(i2.cooldown_remaining, 7.5, "a2: 10 - 2.5")


# ─── Tests: try_cast convenience ─────────────────────────────────────────────

func test_try_cast_routes_to_instance() -> void:
	var owner := _make_owner()
	var reg := AbilityRegistry.new(owner)
	reg.add_ability(FakeAbilityScript.make_ability("zap", 30, 5.0, 0, 6))

	var result := reg.try_cast(&"zap")
	assert_eq(result, AbilityInstance.CastResult.SUCCESS)


func test_try_cast_returns_null_data_when_missing() -> void:
	var reg := AbilityRegistry.new(_make_owner())
	var result := reg.try_cast(&"nonexistent")
	assert_eq(result, AbilityInstance.CastResult.FAILED_NULL_DATA)


func test_is_ready_false_for_missing_ability() -> void:
	var reg := AbilityRegistry.new()
	assert_false(reg.is_ready(&"nonexistent"))


# ─── Tests: enumeration ──────────────────────────────────────────────────────

func test_get_all_abilities_returns_instances() -> void:
	var owner := _make_owner()
	var reg := AbilityRegistry.new(owner)
	reg.add_ability(FakeAbilityScript.make_ability("a1", 0, 5.0))
	reg.add_ability(FakeAbilityScript.make_ability("a2", 0, 5.0))

	var all := reg.get_all_abilities()
	assert_eq(all.size(), 2)
	for entry in all:
		assert_true(entry is AbilityInstance, "entries are AbilityInstance")


func test_get_ability_ids_returns_string_names() -> void:
	var reg := AbilityRegistry.new(_make_owner())
	reg.add_ability(FakeAbilityScript.make_ability("a1", 0, 5.0))
	reg.add_ability(FakeAbilityScript.make_ability("a2", 0, 5.0))

	var ids := reg.get_ability_ids()
	assert_true(&"a1" in ids)
	assert_true(&"a2" in ids)
	assert_eq(ids.size(), 2)
