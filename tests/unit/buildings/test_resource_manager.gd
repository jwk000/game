extends GutTest
##
## Unit tests for ResourceManager autoload (T210 M2).
##
## Covers:
##   - Upkeep tier computation (NONE/LOW/HIGH thresholds)
##   - Population tracking + tier-change signal
##   - Capacity calculation from built buildings
##   - try_spend / grant_capped / refund mutations
##   - Resource overflow detection
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3 D5, §10 G5

var _captured_tier_changes: Array = []
var _captured_capped: Array = []
var _captured_resource_changes: Array = []

# Snapshot of GameState/ResourceManager state before each test.
var _saved_resources: Dictionary
var _saved_buildings: Dictionary
var _saved_pop: int
var _saved_tier: int


func before_each() -> void:
	_captured_tier_changes = []
	_captured_capped = []
	_captured_resource_changes = []
	_saved_resources = GameState.resources.duplicate(true)
	_saved_buildings = GameState.buildings.duplicate(true)
	_saved_pop = ResourceManager.population_used
	_saved_tier = ResourceManager._current_upkeep_tier
	# Reset to clean baseline
	GameState.resources = {"gold": 500, "wood": 300, "food": 100, "mana_crystal": 0, "special": 0}
	GameState.buildings = {}
	ResourceManager.population_used = 0
	ResourceManager._current_upkeep_tier = GameEnums.UpkeepTier.NONE
	EventBus.upkeep_tier_changed.connect(_on_tier_changed)
	EventBus.resource_capped.connect(_on_resource_capped)
	EventBus.resource_changed.connect(_on_resource_changed)


func after_each() -> void:
	if EventBus.upkeep_tier_changed.is_connected(_on_tier_changed):
		EventBus.upkeep_tier_changed.disconnect(_on_tier_changed)
	if EventBus.resource_capped.is_connected(_on_resource_capped):
		EventBus.resource_capped.disconnect(_on_resource_capped)
	if EventBus.resource_changed.is_connected(_on_resource_changed):
		EventBus.resource_changed.disconnect(_on_resource_changed)
	GameState.resources = _saved_resources
	GameState.buildings = _saved_buildings
	ResourceManager.population_used = _saved_pop
	ResourceManager._current_upkeep_tier = _saved_tier


func _on_tier_changed(new_tier: int, old_tier: int) -> void:
	_captured_tier_changes.append([new_tier, old_tier])


func _on_resource_capped(rtype: String) -> void:
	_captured_capped.append(rtype)


func _on_resource_changed(rtype: String, _new_amount: int, delta: int) -> void:
	_captured_resource_changes.append([rtype, delta])


# ─── Upkeep tier (pure function) ────────────────────────────────────────────

func test_upkeep_tier_none_at_zero_pop() -> void:
	assert_eq(ResourceManager.compute_upkeep_tier(0), GameEnums.UpkeepTier.NONE)


func test_upkeep_tier_none_at_threshold_50() -> void:
	# Threshold is "> 50" so exactly 50 stays NONE.
	assert_eq(ResourceManager.compute_upkeep_tier(50), GameEnums.UpkeepTier.NONE)


func test_upkeep_tier_low_just_above_50() -> void:
	assert_eq(ResourceManager.compute_upkeep_tier(51), GameEnums.UpkeepTier.LOW)


func test_upkeep_tier_low_at_threshold_80() -> void:
	# Threshold is "> 80" so exactly 80 stays LOW.
	assert_eq(ResourceManager.compute_upkeep_tier(80), GameEnums.UpkeepTier.LOW)


func test_upkeep_tier_high_just_above_80() -> void:
	assert_eq(ResourceManager.compute_upkeep_tier(81), GameEnums.UpkeepTier.HIGH)


func test_upkeep_tier_high_at_max_pop() -> void:
	assert_eq(ResourceManager.compute_upkeep_tier(100), GameEnums.UpkeepTier.HIGH)


# ─── Tier change signal ─────────────────────────────────────────────────────

func test_set_population_used_emits_tier_changed_when_crossing() -> void:
	ResourceManager.set_population_used(40)  # NONE
	assert_eq(_captured_tier_changes.size(), 0)
	ResourceManager.set_population_used(60)  # crosses to LOW
	assert_eq(_captured_tier_changes.size(), 1)
	assert_eq(_captured_tier_changes[0],
		[GameEnums.UpkeepTier.LOW, GameEnums.UpkeepTier.NONE])


func test_set_population_used_does_not_emit_when_same_tier() -> void:
	ResourceManager.set_population_used(60)  # NONE → LOW
	_captured_tier_changes.clear()
	ResourceManager.set_population_used(70)  # still LOW
	assert_eq(_captured_tier_changes.size(), 0,
		"Same-tier change should not emit signal")


func test_set_population_used_clamps_negative() -> void:
	ResourceManager.set_population_used(-5)
	assert_eq(ResourceManager.population_used, 0)


func test_adjust_population_delta() -> void:
	ResourceManager.set_population_used(50)
	ResourceManager.adjust_population(15)  # 50 → 65 (LOW)
	assert_eq(ResourceManager.population_used, 65)
	assert_eq(_captured_tier_changes.size(), 1)


# ─── Gold upkeep multiplier ─────────────────────────────────────────────────

func test_gold_upkeep_multiplier_per_tier() -> void:
	ResourceManager._current_upkeep_tier = GameEnums.UpkeepTier.NONE
	assert_almost_eq(ResourceManager.get_gold_upkeep_multiplier(), 1.0, 0.001)
	ResourceManager._current_upkeep_tier = GameEnums.UpkeepTier.LOW
	assert_almost_eq(ResourceManager.get_gold_upkeep_multiplier(), 0.75, 0.001)
	ResourceManager._current_upkeep_tier = GameEnums.UpkeepTier.HIGH
	assert_almost_eq(ResourceManager.get_gold_upkeep_multiplier(), 0.50, 0.001)


# ─── Population cap from farms ──────────────────────────────────────────────

func test_population_cap_zero_when_no_farms() -> void:
	GameState.buildings = {}
	assert_eq(ResourceManager.get_population_cap(), 0)


func test_population_cap_sums_built_farms() -> void:
	# Farm Lv1 = 5 pop per GDD §2.3
	GameState.buildings = {
		"farm_1": {"building_id": "farm_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL},
	}
	assert_eq(ResourceManager.get_population_cap(), 5)


func test_population_cap_uses_per_level_value() -> void:
	# Farm Lv3 = 12 pop per GDD
	GameState.buildings = {
		"farm_1": {"building_id": "farm_human", "level": 3, "stage": GameEnums.BuildingStage.NORMAL},
	}
	assert_eq(ResourceManager.get_population_cap(), 12)


func test_population_cap_caps_at_hard_limit() -> void:
	# Lv5 farm = 20 pop. Single farm, so cap stays under POPULATION_HARD_CAP (100).
	GameState.buildings = {
		"farm_1": {"building_id": "farm_human", "level": 5, "stage": GameEnums.BuildingStage.NORMAL},
	}
	var cap: int = ResourceManager.get_population_cap()
	assert_lte(cap, ResourceManager.POPULATION_HARD_CAP)
	assert_eq(cap, 20)


# ─── Capacity from buildings ────────────────────────────────────────────────

func test_default_gold_capacity_when_no_buildings() -> void:
	GameState.buildings = {}
	assert_eq(ResourceManager.get_capacity("gold"), ResourceManager.DEFAULT_GOLD_CAPACITY)


func test_gold_capacity_includes_built_goldmine() -> void:
	# Goldmine Lv2 capacity 2500 + default 1000 = 3500
	GameState.buildings = {
		"gm_1": {"building_id": "goldmine_human", "level": 2, "stage": GameEnums.BuildingStage.NORMAL},
	}
	assert_eq(ResourceManager.get_capacity("gold"),
		ResourceManager.DEFAULT_GOLD_CAPACITY + 2500)


func test_wood_capacity_includes_lumbermill() -> void:
	GameState.buildings = {
		"lm_1": {"building_id": "lumbermill_human", "level": 3, "stage": GameEnums.BuildingStage.NORMAL},
	}
	assert_eq(ResourceManager.get_capacity("wood"),
		ResourceManager.DEFAULT_WOOD_CAPACITY + 4800)


func test_food_capacity_uncapped() -> void:
	assert_eq(ResourceManager.get_capacity("food"), -1)


func test_mana_capacity_uncapped() -> void:
	assert_eq(ResourceManager.get_capacity("mana_crystal"), -1)


# ─── try_spend ──────────────────────────────────────────────────────────────

func test_try_spend_succeeds_with_sufficient_funds() -> void:
	var ok: bool = ResourceManager.try_spend({"gold": 100, "wood": 50})
	assert_true(ok)
	assert_eq(GameState.resources["gold"], 400)
	assert_eq(GameState.resources["wood"], 250)


func test_try_spend_fails_atomically() -> void:
	# Not enough wood — gold should not be touched either
	var ok: bool = ResourceManager.try_spend({"gold": 100, "wood": 9999})
	assert_false(ok)
	assert_eq(GameState.resources["gold"], 500, "Atomic: gold untouched on fail")
	assert_eq(GameState.resources["wood"], 300, "Atomic: wood untouched on fail")


# ─── grant_capped ───────────────────────────────────────────────────────────

func test_grant_capped_within_capacity() -> void:
	# Capacity 1000, current 500, grant 200 → 700, not capped.
	GameState.buildings = {}
	GameState.resources["gold"] = 500
	var summary: Dictionary = ResourceManager.grant_capped({"gold": 200})
	assert_eq(GameState.resources["gold"], 700)
	assert_eq(summary["added"]["gold"], 200)
	assert_eq((summary["capped_keys"] as Array).size(), 0)


func test_grant_capped_exceeds_capacity_clamps() -> void:
	# Capacity 1000, current 900, grant 500 → clamped to 100 added (caps at 1000).
	GameState.buildings = {}
	GameState.resources["gold"] = 900
	var summary: Dictionary = ResourceManager.grant_capped({"gold": 500})
	assert_eq(GameState.resources["gold"], 1000)
	assert_eq(summary["added"]["gold"], 100)
	assert_true("gold" in summary["capped_keys"])
	assert_eq(_captured_capped, ["gold"], "resource_capped should fire")


func test_grant_capped_uncapped_resource_grants_full_amount() -> void:
	# Food has no cap → grant 9999, all received.
	GameState.resources["food"] = 100
	var summary: Dictionary = ResourceManager.grant_capped({"food": 9999})
	assert_eq(GameState.resources["food"], 10099)
	assert_eq(summary["added"]["food"], 9999)
	assert_eq((summary["capped_keys"] as Array).size(), 0)


# ─── refund ─────────────────────────────────────────────────────────────────

func test_refund_default_50_percent() -> void:
	GameState.buildings = {}
	GameState.resources["gold"] = 0
	GameState.resources["wood"] = 0
	ResourceManager.refund({"gold": 200, "wood": 100})
	assert_eq(GameState.resources["gold"], 100, "50% refund of 200 gold")
	assert_eq(GameState.resources["wood"], 50, "50% refund of 100 wood")


func test_refund_custom_fraction() -> void:
	GameState.resources["gold"] = 0
	ResourceManager.refund({"gold": 100}, 0.25)
	assert_eq(GameState.resources["gold"], 25)


func test_refund_floors_partial_units() -> void:
	# 99 * 0.5 = 49.5 → floor to 49
	GameState.resources["gold"] = 0
	ResourceManager.refund({"gold": 99})
	assert_eq(GameState.resources["gold"], 49)


# ─── would_overflow ─────────────────────────────────────────────────────────

func test_would_overflow_true_above_cap() -> void:
	GameState.buildings = {}
	GameState.resources["gold"] = 950
	assert_true(ResourceManager.would_overflow("gold", 100),
		"950 + 100 > 1000 cap")


func test_would_overflow_false_within_cap() -> void:
	GameState.buildings = {}
	GameState.resources["gold"] = 500
	assert_false(ResourceManager.would_overflow("gold", 200))


func test_would_overflow_uncapped_always_false() -> void:
	GameState.resources["food"] = 1000000
	assert_false(ResourceManager.would_overflow("food", 1000000))


# ─── building_constructed signal recompute ──────────────────────────────────

func test_building_constructed_event_recomputes_upkeep() -> void:
	ResourceManager.set_population_used(60)  # LOW
	_captured_tier_changes.clear()
	# Same population — adding a building shouldn't change tier.
	EventBus.building_constructed.emit("farm_human", Vector2i(0, 0))
	assert_eq(_captured_tier_changes.size(), 0)
