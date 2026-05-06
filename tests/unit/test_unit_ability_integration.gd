extends GutTest
##
## Integration test: verify UnitBase auto-loads abilities from UnitData.abilities[]
## via AbilityRegistry on _ready(). Exercises the T110 + T112 wiring end-to-end.
##

# Note: UnitBase extends CharacterBody2D and requires SceneTree to function;
# we use add_child_autofree(...) to ensure proper teardown.


func _spawn(unit_path: String, faction: int = 1) -> UnitBase:
	var data: UnitData = load(unit_path) as UnitData
	assert_not_null(data, "fixture: unit data loaded")
	var u: UnitBase = UnitBase.new()
	u.data = data
	u.faction = faction
	add_child_autofree(u)
	return u


func test_field_priest_loads_priest_heal_ability() -> void:
	var u := _spawn("res://resources/units/human/h3_field_priest.tres")
	assert_not_null(u.abilities, "AbilityRegistry created in _ready")
	assert_eq(u.abilities.size(), 1)
	assert_true(u.abilities.has_ability(&"priest_heal"))
	var inst := u.abilities.get_ability(&"priest_heal")
	assert_eq(inst.caster, u)
	assert_eq(inst.data.mp_cost[0], 50)


func test_sorceress_loads_slow_ability() -> void:
	var u := _spawn("res://resources/units/human/h4_sorceress.tres")
	assert_eq(u.abilities.size(), 1)
	assert_true(u.abilities.has_ability(&"sorceress_slow"))


func test_silver_knight_loads_passive_charge() -> void:
	var u := _spawn("res://resources/units/human/h5_silver_knight.tres")
	assert_eq(u.abilities.size(), 1)
	var inst := u.abilities.get_ability(&"silver_knight_charge")
	assert_not_null(inst)
	assert_true(inst.data.is_passive)


func test_gryphon_rider_loads_storm_hammer() -> void:
	var u := _spawn("res://resources/units/human/h7_gryphon_rider.tres")
	assert_true(u.abilities.has_ability(&"gryphon_storm_hammer"))


func test_crusader_captain_loads_holy_aura() -> void:
	var u := _spawn("res://resources/units/human/h8_crusader_captain.tres")
	var inst := u.abilities.get_ability(&"crusader_holy_aura")
	assert_not_null(inst)
	assert_true(inst.data.is_aura)
	assert_eq(inst.data.aura_radius, 5.0)


func test_squire_has_empty_ability_registry() -> void:
	var u := _spawn("res://resources/units/human/h1_squire.tres")
	assert_not_null(u.abilities)
	assert_eq(u.abilities.size(), 0, "Squire has no special abilities")


func test_longbow_has_empty_ability_registry() -> void:
	var u := _spawn("res://resources/units/human/h2_longbow.tres")
	assert_eq(u.abilities.size(), 0)


func test_catapult_has_empty_ability_registry() -> void:
	var u := _spawn("res://resources/units/human/h6_catapult.tres")
	assert_eq(u.abilities.size(), 0)


func test_buff_manager_attached_to_all_units() -> void:
	# T111 wiring: every UnitBase should have a BuffManager regardless of abilities.
	for unit_path in [
		"res://resources/units/human/h1_squire.tres",
		"res://resources/units/human/h3_field_priest.tres",
		"res://resources/units/human/h8_crusader_captain.tres",
	]:
		var u := _spawn(unit_path)
		assert_not_null(u.buffs, "buffs (BuffManager) initialized for %s" % unit_path)
		assert_eq(u.buffs.size(), 0, "no buffs at spawn")
