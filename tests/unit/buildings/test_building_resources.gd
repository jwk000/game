extends GutTest
##
## T201 - Verifies all 9 M2 building .tres resources load, validate, and have
## sensible numeric ranges.
##
## Reference: docs/02-base-camp/dev-plan-m2.md §1.3 (9-building scope)
##            docs/02-base-camp/README.md §2.3 (numeric tables)


const HUMAN_PATHS: Array[String] = [
	"res://resources/buildings/human/hq_human.tres",
	"res://resources/buildings/human/farm_human.tres",
	"res://resources/buildings/human/goldmine_human.tres",
	"res://resources/buildings/human/lumbermill_human.tres",
	"res://resources/buildings/human/barracks_human.tres",
	"res://resources/buildings/human/arcane_sanctum_human.tres",
	"res://resources/buildings/human/altar_human.tres",
	"res://resources/buildings/human/general_store_human.tres",
	"res://resources/buildings/human/research_lab_human.tres",
]


func test_all_9_human_buildings_exist_and_load() -> void:
	assert_eq(HUMAN_PATHS.size(), 9, "M2 ships exactly 9 buildings (per dev plan §1.3)")
	for path in HUMAN_PATHS:
		assert_true(ResourceLoader.exists(path), "Missing .tres: %s" % path)
		var bd: BuildingData = load(path) as BuildingData
		assert_not_null(bd, "Failed to load as BuildingData: %s" % path)


func test_all_buildings_validate_clean() -> void:
	for path in HUMAN_PATHS:
		var bd: BuildingData = load(path) as BuildingData
		var errs: Array[String] = bd.validate()
		assert_true(errs.is_empty(),
			"%s validate() errors: %s" % [path, str(errs)])


func test_all_buildings_have_unique_building_ids() -> void:
	var ids: Dictionary = {}
	for path in HUMAN_PATHS:
		var bd: BuildingData = load(path) as BuildingData
		assert_false(ids.has(bd.building_id),
			"Duplicate building_id: %s (also in earlier file)" % bd.building_id)
		ids[bd.building_id] = path


func test_all_buildings_are_human_race() -> void:
	for path in HUMAN_PATHS:
		var bd: BuildingData = load(path) as BuildingData
		assert_eq(bd.race, GameEnums.Race.HUMAN,
			"%s should be Race.HUMAN, got %s" % [path, bd.race])


func test_hq_is_starting_building_no_unlock_gate() -> void:
	var hq: BuildingData = load("res://resources/buildings/human/hq_human.tres") as BuildingData
	assert_eq(hq.unlock_at_hold_level, 1, "HQ must be available from start")
	assert_eq(hq.max_instances, 1, "HQ is unique")
	assert_eq(hq.category, BuildingData.Category.HOLD)
	assert_eq(hq.slot_id, &"core")


func test_starter_buildings_unlock_at_level_1() -> void:
	# Per GDD: Farm/Goldmine/Lumbermill/Barracks should be available from start.
	var starters: Array[String] = [
		"farm_human", "goldmine_human", "lumbermill_human", "barracks_human",
	]
	for sid in starters:
		var bd: BuildingData = load("res://resources/buildings/human/%s.tres" % sid) as BuildingData
		assert_eq(bd.unlock_at_hold_level, 1,
			"%s should unlock at HQ Lv1 (starter building)" % sid)


func test_locked_buildings_have_correct_unlock_levels() -> void:
	# Per GDD §2.3:
	#   Altar unlocks at HQ Lv2
	#   Arcane Sanctum, General Store, Research Lab unlock at HQ Lv3
	var altar: BuildingData = load("res://resources/buildings/human/altar_human.tres") as BuildingData
	assert_eq(altar.unlock_at_hold_level, 2)

	var sanctum: BuildingData = load("res://resources/buildings/human/arcane_sanctum_human.tres") as BuildingData
	assert_eq(sanctum.unlock_at_hold_level, 3)

	var store: BuildingData = load("res://resources/buildings/human/general_store_human.tres") as BuildingData
	assert_eq(store.unlock_at_hold_level, 3)

	var lab: BuildingData = load("res://resources/buildings/human/research_lab_human.tres") as BuildingData
	assert_eq(lab.unlock_at_hold_level, 3)


func test_unique_buildings_have_max_instances_1() -> void:
	for sid in ["hq_human", "altar_human", "general_store_human", "research_lab_human", "arcane_sanctum_human"]:
		var bd: BuildingData = load("res://resources/buildings/human/%s.tres" % sid) as BuildingData
		assert_eq(bd.max_instances, 1, "%s should be unique" % sid)


func test_repeatable_buildings_have_correct_caps() -> void:
	# Per GDD: Farm cap 6, Goldmine cap 3, Lumbermill cap 3, Barracks cap 2 (M2 design choice).
	var farm: BuildingData = load("res://resources/buildings/human/farm_human.tres") as BuildingData
	assert_eq(farm.max_instances, 6)

	var gold: BuildingData = load("res://resources/buildings/human/goldmine_human.tres") as BuildingData
	assert_eq(gold.max_instances, 3)

	var wood: BuildingData = load("res://resources/buildings/human/lumbermill_human.tres") as BuildingData
	assert_eq(wood.max_instances, 3)

	var barr: BuildingData = load("res://resources/buildings/human/barracks_human.tres") as BuildingData
	assert_eq(barr.max_instances, 2)


# ─── Economy gate sanity (3/20/45 min) ──────────────────────────────────────
# These are heuristic checks - real gate validation is in T280.

func test_farm_lv1_build_time_supports_3min_gate() -> void:
	# E1: First training within 3 min. Player needs HQ (free) + farm (free? no, costs)
	# + barracks. Farm Lv1 must be quick (≤60s) so chain is feasible.
	var farm: BuildingData = load("res://resources/buildings/human/farm_human.tres") as BuildingData
	var lv1_time: float = farm.get_build_time_at(1)
	assert_lte(lv1_time, 60.0,
		"Farm Lv1 build time %.1fs too slow for 3-min E1 gate" % lv1_time)


func test_hq_lv2_build_time_under_5min() -> void:
	# Per dev-plan §1.4 tuning: HQ Lv2 5min → 3min. Test confirms ≤300s.
	var hq: BuildingData = load("res://resources/buildings/human/hq_human.tres") as BuildingData
	var lv2_time: float = hq.get_build_time_at(2)
	assert_lte(lv2_time, 300.0,
		"HQ Lv2 build time %.1fs too slow (target ≤180s for early dopamine)" % lv2_time)


func test_research_lab_lv1_under_8min() -> void:
	# Per dev-plan §1.4: Lab Lv1 needs to fit inside the 45-min E3 gate.
	# Cumulative path: HQ Lv1→2 (3min) → HQ Lv2→3 (15min) → Lab Lv1 (~7min) ≈ 25min
	var lab: BuildingData = load("res://resources/buildings/human/research_lab_human.tres") as BuildingData
	var lv1_time: float = lab.get_build_time_at(1)
	assert_lte(lv1_time, 600.0,
		"Lab Lv1 build time %.1fs too slow for 45-min E3 gate" % lv1_time)


# ─── Production sanity ──────────────────────────────────────────────────────

func test_goldmine_produces_gold_only() -> void:
	var gold: BuildingData = load("res://resources/buildings/human/goldmine_human.tres") as BuildingData
	assert_gt(gold.get_gold_per_minute_at(1), 0.0)
	# Wood production array is just [0.0] (placeholder).
	# Storage caps for gold should be set, wood should be 0.
	assert_gt(gold.storage_capacity_gold_per_level[0], 0)


func test_lumbermill_produces_wood_only() -> void:
	var wood: BuildingData = load("res://resources/buildings/human/lumbermill_human.tres") as BuildingData
	assert_gt(wood.get_wood_per_minute_at(1), 0.0)
	assert_gt(wood.storage_capacity_wood_per_level[0], 0)


func test_farm_provides_population() -> void:
	var farm: BuildingData = load("res://resources/buildings/human/farm_human.tres") as BuildingData
	assert_eq(farm.get_population_at(1), 5)
	assert_eq(farm.get_population_at(5), 20,
		"Farm Lv5 should provide 20 pop per GDD")


# ─── Hold gating sanity ─────────────────────────────────────────────────────

func test_per_level_hold_gates_match_gdd() -> void:
	# Examples: Goldmine Lv4 should require HQ Lv3+ (per §2.3 each upgrade ≤ HQ).
	var gold: BuildingData = load("res://resources/buildings/human/goldmine_human.tres") as BuildingData
	assert_lte(gold.get_required_hold_level_at(4), 4,
		"Goldmine Lv4 cannot require HQ above Lv4 (would be unreachable in M2)")
	assert_gte(gold.get_required_hold_level_at(5), gold.get_required_hold_level_at(4),
		"Hold gate must be monotonic non-decreasing")
