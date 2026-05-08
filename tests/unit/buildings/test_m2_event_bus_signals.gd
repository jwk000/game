extends GutTest
##
## Unit tests for M2 EventBus signal additions (T202).
##
## Verifies signals exist, have the expected argument count, and can be
## emitted+received with the documented payload shape.
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3.3 + scripts/core/event_bus.gd

var _captured: Array = []


func before_each() -> void:
	_captured = []


func _capture(arg0 = null, arg1 = null, arg2 = null, arg3 = null) -> void:
	# Generic capture - records any number of args (up to 4).
	var row: Array = []
	for a in [arg0, arg1, arg2, arg3]:
		if a != null:
			row.append(a)
	_captured.append(row)


# ─── Signal existence ───────────────────────────────────────────────────────

func test_construction_signals_exist() -> void:
	assert_true(EventBus.has_signal("construction_enqueued"))
	assert_true(EventBus.has_signal("construction_progress"))
	assert_true(EventBus.has_signal("construction_completed"))
	assert_true(EventBus.has_signal("construction_cancelled"))


func test_training_signals_exist() -> void:
	assert_true(EventBus.has_signal("training_enqueued"))
	assert_true(EventBus.has_signal("training_completed"))
	assert_true(EventBus.has_signal("training_blocked_by_pop"))


func test_research_signal_exists() -> void:
	assert_true(EventBus.has_signal("research_enqueued"))


func test_upkeep_offline_queue_signals_exist() -> void:
	assert_true(EventBus.has_signal("upkeep_tier_changed"))
	assert_true(EventBus.has_signal("offline_progress_settled"))
	assert_true(EventBus.has_signal("queue_slot_unlocked"))


# ─── Emit + receive smoke tests ─────────────────────────────────────────────

func test_construction_enqueued_can_be_emitted_and_received() -> void:
	EventBus.construction_enqueued.connect(_capture)
	EventBus.construction_enqueued.emit("hq", 2, 0)
	assert_eq(_captured.size(), 1)
	assert_eq(_captured[0], ["hq", 2, 0])
	EventBus.construction_enqueued.disconnect(_capture)


func test_offline_progress_settled_carries_summary_dict() -> void:
	EventBus.offline_progress_settled.connect(_capture)
	var summary: Dictionary = {
		"gold": 1234,
		"wood": 567,
		"food": 0,
		"completed_jobs": 1,
		"capped_resources": ["gold"],
	}
	EventBus.offline_progress_settled.emit(summary)
	assert_eq(_captured.size(), 1)
	assert_eq(_captured[0][0], summary)
	EventBus.offline_progress_settled.disconnect(_capture)


func test_upkeep_tier_changed_uses_int_tiers() -> void:
	EventBus.upkeep_tier_changed.connect(_capture)
	EventBus.upkeep_tier_changed.emit(GameEnums.UpkeepTier.LOW, GameEnums.UpkeepTier.NONE)
	assert_eq(_captured[0], [GameEnums.UpkeepTier.LOW, GameEnums.UpkeepTier.NONE])
	EventBus.upkeep_tier_changed.disconnect(_capture)


# ─── M2 enums ───────────────────────────────────────────────────────────────

func test_upkeep_tier_enum_values() -> void:
	assert_eq(GameEnums.UpkeepTier.NONE, 0)
	assert_eq(GameEnums.UpkeepTier.LOW, 1)
	assert_eq(GameEnums.UpkeepTier.HIGH, 2)


func test_building_stage_enum_values() -> void:
	assert_eq(GameEnums.BuildingStage.PLACEHOLDER, 0)
	assert_eq(GameEnums.BuildingStage.UNDER_CONSTRUCTION, 1)
	assert_eq(GameEnums.BuildingStage.NORMAL, 2)
	assert_eq(GameEnums.BuildingStage.DAMAGED, 3)


func test_queue_type_enum_values() -> void:
	assert_eq(GameEnums.QueueType.CONSTRUCTION, 0)
	assert_eq(GameEnums.QueueType.TRAINING, 1)
	assert_eq(GameEnums.QueueType.RESEARCH, 2)
