extends GutTest
##
## ProductionManager tests (T230a — resource production only).
##
## Covers: rate aggregation, upkeep multiplier, capacity capping, offline
## catch-up (cap + clamp), tick math accuracy, building event recompute,
## save/load round-trip, reset.

var _saved_resources: Dictionary
var _saved_buildings: Dictionary
var _saved_pop_used: int

func before_each() -> void:
	# Snapshot autoload state.
	_saved_resources = GameState.resources.duplicate(true)
	_saved_buildings = GameState.buildings.duplicate(true)
	_saved_pop_used = ResourceManager.population_used

	# Clean slate: only HQ exists (BuildingManager bootstrap behavior).
	GameState.buildings = {
		"hq": {"building_id": "hq_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL}
	}
	GameState.resources = {
		"gold": 100,
		"wood": 100,
		"food": 0,
		"mana_crystal": 0,
		"special": 0,
	}
	ResourceManager.set_population_used(0)
	ProductionManager.reset_for_new_game()


func after_each() -> void:
	GameState.resources = _saved_resources
	GameState.buildings = _saved_buildings
	ResourceManager.set_population_used(_saved_pop_used)
	ProductionManager.reset_for_new_game()


# ─── Rate aggregation ─────────────────────────────────────────────────────

func test_no_producing_buildings_zero_rates() -> void:
	# HQ alone (no goldmine/lumbermill). Both rates should be 0.
	assert_eq(ProductionManager.get_base_gold_per_minute(), 0.0,
		"HQ-only should produce no gold")
	assert_eq(ProductionManager.get_base_wood_per_minute(), 0.0,
		"HQ-only should produce no wood")


func test_built_goldmine_contributes_lv1_rate() -> void:
	# goldmine_human Lv1 = 1.667 gold/min per .tres
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human",
		"level": 1,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	# Notify ProductionManager via the same path BuildingManager would use.
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	assert_almost_eq(ProductionManager.get_base_gold_per_minute(), 1.667, 0.01,
		"Goldmine Lv1 should contribute ~1.667 gold/min")
	assert_eq(ProductionManager.get_base_wood_per_minute(), 0.0,
		"Goldmine should not produce wood")


func test_built_lumbermill_contributes_lv1_rate() -> void:
	GameState.buildings["lm_1"] = {
		"building_id": "lumbermill_human",
		"level": 1,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("lumbermill_human", Vector2i.ZERO)
	assert_almost_eq(ProductionManager.get_base_wood_per_minute(), 1.333, 0.01,
		"Lumbermill Lv1 should contribute ~1.333 wood/min")
	assert_eq(ProductionManager.get_base_gold_per_minute(), 0.0,
		"Lumbermill should not produce gold")


func test_higher_level_uses_correct_index() -> void:
	# goldmine Lv3 = 10.0 gold/min per .tres
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human",
		"level": 3,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_upgraded.emit("goldmine_human", 3)
	assert_almost_eq(ProductionManager.get_base_gold_per_minute(), 10.0, 0.01,
		"Goldmine Lv3 should be 10.0 gold/min")


func test_multiple_buildings_summed() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	GameState.buildings["gm_2"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	assert_almost_eq(ProductionManager.get_base_gold_per_minute(), 3.334, 0.01,
		"Two Lv1 goldmines should sum to ~3.334 gold/min")


func test_under_construction_buildings_excluded() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human",
		"level": 1,
		"stage": GameEnums.BuildingStage.UNDER_CONSTRUCTION,
	}
	EventBus.building_constructed.emit("dummy", Vector2i.ZERO)
	assert_eq(ProductionManager.get_base_gold_per_minute(), 0.0,
		"Under-construction goldmine should not produce")


# ─── Upkeep multiplier ────────────────────────────────────────────────────

func test_effective_gold_at_low_upkeep() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	# pop > 50 triggers LOW tier (-25%)
	ResourceManager.set_population_used(60)
	# 1.667 * 0.75 = 1.250
	assert_almost_eq(ProductionManager.get_effective_gold_per_minute(), 1.667 * 0.75, 0.01,
		"LOW upkeep should multiply gold by 0.75")


func test_effective_gold_at_high_upkeep() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	# pop > 80 triggers HIGH tier (-50%)
	ResourceManager.set_population_used(90)
	assert_almost_eq(ProductionManager.get_effective_gold_per_minute(), 1.667 * 0.5, 0.01,
		"HIGH upkeep should multiply gold by 0.50")


func test_wood_unaffected_by_upkeep() -> void:
	GameState.buildings["lm_1"] = {
		"building_id": "lumbermill_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("lumbermill_human", Vector2i.ZERO)
	ResourceManager.set_population_used(90)  # HIGH tier
	assert_almost_eq(ProductionManager.get_effective_wood_per_minute(), 1.333, 0.01,
		"Wood should ignore upkeep multiplier")


# ─── Tick accumulation ────────────────────────────────────────────────────

func test_tick_accumulates_fractional_until_threshold() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	# Lv1 rate = 1.667 gold/min = 0.0278 gold/sec
	# 30 seconds → 0.834 gold accumulated, NOT enough to grant 1 yet.
	var gold_before: int = int(GameState.resources["gold"])
	ProductionManager.tick(30.0)
	assert_eq(int(GameState.resources["gold"]), gold_before,
		"30s at 1.667/min should NOT yet emit a whole gold")
	# Another 30s = 60s total → 1.667 gold → grants 1, keeps 0.667 in buffer.
	ProductionManager.tick(30.0)
	assert_eq(int(GameState.resources["gold"]), gold_before + 1,
		"60s should grant exactly 1 gold")


func test_tick_zero_delta_no_op() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	var gold_before: int = int(GameState.resources["gold"])
	ProductionManager.tick(0.0)
	ProductionManager.tick(-1.0)
	assert_eq(int(GameState.resources["gold"]), gold_before,
		"Zero/negative delta should not advance production")


# ─── Capacity capping ─────────────────────────────────────────────────────

func test_tick_grant_capped_at_storage() -> void:
	# Lv5 goldmine adds 35000 storage on top of DEFAULT_GOLD_CAPACITY (1000) = 36000.
	# Set gold to (cap - 1) so any grant at all would overflow.
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 5, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	var cap: int = ResourceManager.get_capacity("gold")
	GameState.resources["gold"] = cap - 1
	# Lv5 rate = 58.333/min → 60s = 58 gold attempted; cap clamps to 1.
	ProductionManager.tick(60.0)
	assert_lte(int(GameState.resources["gold"]), cap,
		"Gold should not exceed capacity cap (effective=%d)" % cap)


# ─── Offline catch-up ─────────────────────────────────────────────────────

func test_settle_offline_zero_elapsed_returns_empty() -> void:
	var result: Dictionary = ProductionManager.settle_offline(0)
	assert_eq(result.get("elapsed_sec", -1), 0)
	assert_true(result.get("added", {}).is_empty(),
		"Zero elapsed should grant nothing")


func test_settle_offline_negative_elapsed_returns_empty() -> void:
	var result: Dictionary = ProductionManager.settle_offline(-100)
	assert_eq(result.get("elapsed_sec", -1), 0)
	assert_true(result.get("added", {}).is_empty())


func test_settle_offline_grants_correct_amount() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	# Boost capacity so we don't hit cap (need a high-level mine for that).
	# Or just verify the math: 600 sec = 10 min × 1.667 = 16.67 → 16 gold.
	GameState.resources["gold"] = 0
	var result: Dictionary = ProductionManager.settle_offline(600)
	# Capped at default 1000 cap, so 16 should fit.
	assert_eq(result.get("added", {}).get("gold", 0), 16,
		"10 min at 1.667/min should grant 16 gold (floor)")
	assert_eq(result.get("elapsed_sec", -1), 600)


func test_settle_offline_clamps_to_8_hours() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	# 100 hours = 360000 sec → must clamp to 28800.
	var result: Dictionary = ProductionManager.settle_offline(360000)
	assert_eq(result.get("elapsed_sec", -1), 28800,
		"Offline elapsed must clamp to OFFLINE_CAP_SEC (8h)")


func test_settle_offline_capped_at_storage() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	# goldmine Lv1 storage = 1000 + DEFAULT_GOLD_CAPACITY 1000 = effective cap 2000.
	# 8h offline @ 1.667/min = 800 → starting near cap should overflow.
	# Set gold to 1950, expect cap at 2000 with 'gold' in capped_keys.
	GameState.resources["gold"] = 1950
	var result: Dictionary = ProductionManager.settle_offline(28800)
	var cap: int = ResourceManager.get_capacity("gold")
	assert_lte(int(GameState.resources["gold"]), cap,
		"Offline grant must respect storage cap (effective=%d)" % cap)
	assert_true(result.get("capped_keys", []).has("gold"),
		"capped_keys must report 'gold' when overflow occurred")


func test_settle_offline_uses_upkeep_multiplier() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	ResourceManager.set_population_used(90)  # HIGH tier (×0.5)
	GameState.resources["gold"] = 0
	# 600 sec = 10 min × 1.667 × 0.5 = 8.33 → 8 gold
	var result: Dictionary = ProductionManager.settle_offline(600)
	assert_eq(result.get("added", {}).get("gold", 0), 8,
		"Offline settlement must apply upkeep multiplier")


# ─── Save/Load ────────────────────────────────────────────────────────────

func test_to_dict_contains_buffers() -> void:
	GameState.buildings["gm_1"] = {
		"building_id": "goldmine_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL,
	}
	EventBus.building_constructed.emit("goldmine_human", Vector2i.ZERO)
	ProductionManager.tick(30.0)  # Accumulates ~0.834 gold in buffer
	var d: Dictionary = ProductionManager.to_dict()
	assert_true(d.has("gold_buffer"))
	assert_true(d.has("wood_buffer"))
	assert_true(d.has("last_tick_unix"))
	assert_gt(float(d["gold_buffer"]), 0.0, "Gold buffer should be non-zero after partial tick")


func test_from_dict_restores_buffers() -> void:
	ProductionManager.from_dict({
		"gold_buffer": 0.5,
		"wood_buffer": 0.25,
		"last_tick_unix": 1700000000,
	})
	# Verify by adding more accumulation: rate=0/min (no buildings) but buffers set.
	# Tick should not grant anything (buffer < 1.0 still even after).
	# We can't read private buffers directly but can check via to_dict round-trip.
	var d: Dictionary = ProductionManager.to_dict()
	assert_almost_eq(float(d["gold_buffer"]), 0.5, 0.001)
	assert_almost_eq(float(d["wood_buffer"]), 0.25, 0.001)


# ─── Reset ────────────────────────────────────────────────────────────────

func test_reset_for_new_game_clears_buffers() -> void:
	ProductionManager.from_dict({
		"gold_buffer": 0.99,
		"wood_buffer": 0.99,
		"last_tick_unix": 0,
	})
	ProductionManager.reset_for_new_game()
	var d: Dictionary = ProductionManager.to_dict()
	assert_eq(float(d["gold_buffer"]), 0.0)
	assert_eq(float(d["wood_buffer"]), 0.0)
