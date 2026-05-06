extends GutTest
##
## Smoke tests for T112 Iron Pact .tres resources — verify all 13 buffs +
## 13 abilities load successfully and pass their own validate() methods.
##
## Reference: docs/06-combat-skills/README.md §6.4.5 implementation manifest
##

const BUFF_IDS: Array = [
	"buff_charge_speed",
	"buff_charge_first_strike",
	"debuff_slow_arcane",
	"debuff_stun_storm_hammer",
	"aura_holy_protection",
	"aura_devotion",
	"buff_divine_shield",
	"buff_lightning_shield",
	"passive_spell_empower",
	"debuff_tempest_storm",
	"buff_dispel_immunity_marker",
	"buff_potion_cleanse_marker",
	"buff_death_immunity",
]

const ABILITY_IDS: Array = [
	"priest_heal",
	"sorceress_slow",
	"silver_knight_charge",
	"gryphon_storm_hammer",
	"crusader_holy_aura",
	"duke_holy_light",
	"duke_devotion_aura",
	"duke_divine_shield",
	"duke_resurrection",
	"magus_chain_lightning",
	"magus_lightning_shield",
	"magus_spell_empower",
	"magus_tempest",
]


func test_all_13_buffs_load() -> void:
	for id in BUFF_IDS:
		var path: String = "res://resources/buffs/%s.tres" % id
		var res: Resource = load(path)
		assert_not_null(res, "Failed to load: %s" % path)
		assert_true(res is BuffData, "Not a BuffData: %s" % path)
		var bd: BuffData = res as BuffData
		assert_eq(String(bd.buff_id), id, "buff_id mismatch in %s" % path)
		assert_eq(bd.validate().size(), 0, "validate() failed for %s: %s" % [id, bd.validate()])


func test_all_13_abilities_load() -> void:
	for id in ABILITY_IDS:
		var path: String = "res://resources/abilities/iron_pact/%s.tres" % id
		var res: Resource = load(path)
		assert_not_null(res, "Failed to load: %s" % path)
		assert_true(res is AbilityData, "Not an AbilityData: %s" % path)
		var ad: AbilityData = res as AbilityData
		assert_eq(String(ad.ability_id), id, "ability_id mismatch in %s" % path)


func test_priest_heal_has_expected_values() -> void:
	var ad: AbilityData = load("res://resources/abilities/iron_pact/priest_heal.tres") as AbilityData
	assert_eq(ad.mp_cost[0], 50)
	assert_eq(ad.cooldown_sec[0], 8.0)
	assert_eq(ad.cast_range, 4)
	assert_eq(ad.target_type, GameEnums.TargetType.ALLY_INCLUDING_SELF)
	assert_eq(ad.primary_value[0], 120.0)


func test_sorceress_slow_applies_debuff() -> void:
	var ad: AbilityData = load("res://resources/abilities/iron_pact/sorceress_slow.tres") as AbilityData
	assert_eq(ad.applies_buffs.size(), 1)
	var buff: BuffData = ad.applies_buffs[0] as BuffData
	assert_eq(String(buff.buff_id), "debuff_slow_arcane")
	assert_eq(buff.move_speed_multiplier, 0.6)
	assert_eq(buff.duration_sec, 8.0)


func test_silver_knight_charge_applies_two_buffs() -> void:
	var ad: AbilityData = load("res://resources/abilities/iron_pact/silver_knight_charge.tres") as AbilityData
	assert_true(ad.is_passive, "charge is passive")
	assert_eq(ad.applies_buffs.size(), 2)
	var buff_ids: Array = []
	for b in ad.applies_buffs:
		buff_ids.append(String((b as BuffData).buff_id))
	assert_true("buff_charge_speed" in buff_ids)
	assert_true("buff_charge_first_strike" in buff_ids)


func test_gryphon_storm_hammer_stuns() -> void:
	var ad: AbilityData = load("res://resources/abilities/iron_pact/gryphon_storm_hammer.tres") as AbilityData
	assert_eq(ad.cooldown_sec[0], 30.0)
	assert_eq(ad.primary_value[0], 200.0)
	var stun_buff: BuffData = ad.applies_buffs[0] as BuffData
	assert_true(stun_buff.stuns)
	assert_eq(stun_buff.duration_sec, 2.0)


func test_crusader_holy_aura_is_aura() -> void:
	var ad: AbilityData = load("res://resources/abilities/iron_pact/crusader_holy_aura.tres") as AbilityData
	assert_true(ad.is_aura)
	assert_true(ad.is_passive)
	assert_eq(ad.aura_radius, 5.0)


func test_duke_divine_shield_per_level_duration() -> void:
	var ad: AbilityData = load("res://resources/abilities/iron_pact/duke_divine_shield.tres") as AbilityData
	assert_eq(ad.max_level, 3)
	assert_eq(ad.duration_sec.size(), 3)
	assert_eq(ad.duration_sec[0], 5.0)
	assert_eq(ad.duration_sec[1], 8.0)
	assert_eq(ad.duration_sec[2], 12.0)
	assert_eq(ad.target_type, GameEnums.TargetType.SELF)


func test_duke_resurrection_is_ultimate() -> void:
	var ad: AbilityData = load("res://resources/abilities/iron_pact/duke_resurrection.tres") as AbilityData
	assert_eq(ad.slot, AbilityData.AbilitySlot.HERO_R)
	assert_eq(ad.unlock_at_hero_level, 6)
	assert_eq(ad.cooldown_sec[0], 240.0)
	assert_eq(ad.mp_cost[0], 250)


func test_magus_chain_lightning_per_level_damage() -> void:
	var ad: AbilityData = load("res://resources/abilities/iron_pact/magus_chain_lightning.tres") as AbilityData
	assert_eq(ad.primary_value[0], 100.0)
	assert_eq(ad.primary_value[1], 175.0)
	assert_eq(ad.primary_value[2], 250.0)


func test_debuff_tempest_storm_stack_instances_max_5() -> void:
	var bd: BuffData = load("res://resources/buffs/debuff_tempest_storm.tres") as BuffData
	assert_eq(bd.diff_source_rule, BuffData.DiffSourceRule.STACK_INSTANCES)
	assert_eq(bd.max_stacks, 5)
	assert_eq(bd.tick_interval_sec, 1.0)
	assert_eq(bd.primary_value, 60.0)


func test_aura_holy_protection_is_permanent() -> void:
	var bd: BuffData = load("res://resources/buffs/aura_holy_protection.tres") as BuffData
	assert_true(bd.is_permanent())
	assert_eq(bd.damage_taken_multiplier, 0.85)
	assert_false(bd.is_dispellable, "auras should not be dispelable")


func test_buff_divine_shield_grants_invuln_and_disarm() -> void:
	var bd: BuffData = load("res://resources/buffs/buff_divine_shield.tres") as BuffData
	assert_true(bd.grants_invuln)
	assert_true(bd.disarms, "shielded unit cannot attack")
