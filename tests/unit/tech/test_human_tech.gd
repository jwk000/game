extends GutTest
##
## Validation tests for the 5 T1 human tech .tres files (T250).
##
## Each .tres must:
##   - Load cleanly as TechData
##   - Have correct tech_id matching filename
##   - Be human race (Race.HUMAN = 1)
##   - Require hold_level >= 4 (T1 tier per GDD §4.1)
##   - Have research_lab as researched_at marker
##   - Carry exactly one effect at level 1
##   - Have positive cost + duration
##
## Reference: docs/02-base-camp/dev-plan-m2.md §4 T250
##            docs/04-tech-tree/README.md §4.3

const TECH_ROOT: String = "res://resources/tech/human"

const T1_TECH_IDS: Array[String] = [
	"t1_iron_weapons",
	"t1_steel_armor",
	"t1_advanced_archery",
	"t1_priest_training",
	"t1_arcane_studies",
]


func test_all_five_t1_tech_files_exist_and_load() -> void:
	for tech_id in T1_TECH_IDS:
		var path: String = "%s/%s.tres" % [TECH_ROOT, tech_id]
		assert_true(ResourceLoader.exists(path), "Missing: %s" % path)
		var data: TechData = load(path) as TechData
		assert_not_null(data, "Failed to load TechData: %s" % path)
		assert_eq(String(data.tech_id), tech_id,
			"tech_id mismatch in %s" % path)


func test_all_techs_are_human_race() -> void:
	for tech_id in T1_TECH_IDS:
		var data: TechData = load("%s/%s.tres" % [TECH_ROOT, tech_id]) as TechData
		assert_eq(data.race, GameEnums.Race.HUMAN,
			"%s should be HUMAN race" % tech_id)


func test_all_techs_require_hold_level_4() -> void:
	for tech_id in T1_TECH_IDS:
		var data: TechData = load("%s/%s.tres" % [TECH_ROOT, tech_id]) as TechData
		assert_eq(data.requires_hold_level, 4,
			"%s should require hold level 4 (T1 tier)" % tech_id)


func test_all_techs_research_at_research_lab() -> void:
	for tech_id in T1_TECH_IDS:
		var data: TechData = load("%s/%s.tres" % [TECH_ROOT, tech_id]) as TechData
		assert_eq(String(data.researched_at), "research_lab",
			"%s should be researched at research_lab" % tech_id)


func test_all_techs_have_positive_cost_and_duration() -> void:
	for tech_id in T1_TECH_IDS:
		var data: TechData = load("%s/%s.tres" % [TECH_ROOT, tech_id]) as TechData
		assert_gt(data.get_cost_gold_at(1), 0, "%s gold cost > 0" % tech_id)
		assert_gt(data.get_cost_wood_at(1), 0, "%s wood cost > 0" % tech_id)
		assert_gt(data.get_research_time_at(1), 0.0,
			"%s research time > 0" % tech_id)


func test_priest_training_unlocks_h3_field_priest() -> void:
	var data: TechData = load("%s/t1_priest_training.tres" % TECH_ROOT) as TechData
	var eff: Dictionary = data.get_effects_at(1)
	assert_eq(String(eff.get("type", "")), "unlock_unit")
	assert_eq(String(eff.get("unit_id", "")), "h3_field_priest")


func test_arcane_studies_unlocks_h4_sorceress() -> void:
	var data: TechData = load("%s/t1_arcane_studies.tres" % TECH_ROOT) as TechData
	var eff: Dictionary = data.get_effects_at(1)
	assert_eq(String(eff.get("type", "")), "unlock_unit")
	assert_eq(String(eff.get("unit_id", "")), "h4_sorceress")


func test_iron_weapons_buffs_human_infantry_attack() -> void:
	var data: TechData = load("%s/t1_iron_weapons.tres" % TECH_ROOT) as TechData
	var eff: Dictionary = data.get_effects_at(1)
	assert_eq(String(eff.get("type", "")), "unit_attack_pct")
	assert_eq(String(eff.get("target", "")), "human_infantry")
	assert_almost_eq(float(eff.get("value", 0.0)), 0.10, 0.001)


func test_t1_research_costs_within_gdd_band() -> void:
	# Per GDD §4.6: T1 = 500-2000 gold / 200-1000 wood / 5-15 min.
	for tech_id in T1_TECH_IDS:
		var data: TechData = load("%s/%s.tres" % [TECH_ROOT, tech_id]) as TechData
		var gold: int = data.get_cost_gold_at(1)
		var wood: int = data.get_cost_wood_at(1)
		var time_sec: float = data.get_research_time_at(1)
		assert_between(gold, 500, 2000, "%s gold within T1 band" % tech_id)
		assert_between(wood, 200, 1000, "%s wood within T1 band" % tech_id)
		assert_between(time_sec, 300.0, 900.0,
			"%s time within T1 band (5-15 min)" % tech_id)
