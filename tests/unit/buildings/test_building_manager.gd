extends GutTest
##
## T221.11 - Verifies BuildingManager autoload (construction/upgrade queue,
## eligibility, refunds, slot unlock, offline settle, save round-trip).
##
## Reference: docs/02-base-camp/dev-plan-m2.md §4 T221
##            scripts/buildings/building_manager.gd
##
## Each test starts from a clean BuildingManager + GameState state (HQ Lv1, +1 queue slot,
## generous resources). Tests with HQ Lv >= 3 set GameState.buildings directly +
## call internal recompute (no need to actually upgrade).


# Snapshots so we can restore after the suite.
var _saved_resources: Dictionary
var _saved_buildings: Dictionary
var _saved_pop: int


func before_each() -> void:
	_saved_resources = GameState.resources.duplicate(true)
	_saved_buildings = GameState.buildings.duplicate(true)
	_saved_pop = ResourceManager.population_used

	# Generous resources for tests.
	GameState.resources = {
		"gold": 100000,
		"wood": 100000,
		"food": 100,
		"mana_crystal": 0,
		"special": 0,
	}
	# Reset buildings to bare HQ Lv1.
	GameState.buildings = {}
	BuildingManager.reset_for_new_game()


func after_each() -> void:
	# Clear all in-flight jobs first to avoid leaks across tests.
	for job_id in BuildingManager._jobs.keys().duplicate():
		BuildingManager.cancel_job(job_id)
	GameState.resources = _saved_resources
	GameState.buildings = _saved_buildings
	ResourceManager.population_used = _saved_pop


# ─── Bootstrap & State ───────────────────────────────────────────────────────

func test_bootstrap_seeds_hq_at_level_1() -> void:
	assert_true(GameState.buildings.has("hq"), "HQ slot is auto-seeded")
	assert_eq(int(GameState.buildings["hq"].get("level", 0)), 1, "HQ starts at Lv1")
	assert_eq(BuildingManager.get_hq_level(), 1, "get_hq_level matches")


func test_initial_queue_capacity_is_one() -> void:
	assert_eq(BuildingManager.get_queue_capacity(), 1, "HQ Lv1 → 1 queue slot")
	assert_eq(BuildingManager.get_queue_used(), 0, "No jobs at start")
	assert_true(BuildingManager.has_free_queue_slot(), "Slot 0 is free")


# ─── Enqueue construction (NEW build) ────────────────────────────────────────

func test_enqueue_construction_succeeds_with_valid_inputs() -> void:
	var result: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	assert_true(result.get("ok", false), "Should succeed: %s" % result.get("err", ""))
	assert_eq(BuildingManager.get_queue_used(), 1, "One slot used")
	assert_true(GameState.resources["gold"] < 100000, "Gold was deducted")


func test_enqueue_construction_fails_on_unknown_building() -> void:
	var r: Dictionary = BuildingManager.enqueue_construction(&"bogus_xx", &"slot_x")
	assert_false(r.get("ok", true))
	assert_eq(r.get("err", ""), BuildingManager.ERR_UNKNOWN_BUILDING)


func test_enqueue_construction_fails_when_slot_occupied() -> void:
	var r1: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	assert_true(r1.get("ok", false))
	# Force HQ to Lv3 so we have 2 queue slots and capacity isn't the limiter.
	GameState.buildings["hq"]["level"] = 3
	BuildingManager._recompute_queue_capacity()
	var r2: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	assert_false(r2.get("ok", true))
	assert_eq(r2.get("err", ""), BuildingManager.ERR_SLOT_OCCUPIED)


func test_enqueue_construction_fails_when_hold_level_too_low() -> void:
	# arcane_sanctum_human requires HQ Lv3 (per dev-plan numeric tables).
	# Verify by leaving HQ at Lv1.
	var r: Dictionary = BuildingManager.enqueue_construction(&"arcane_sanctum_human", &"arcane_1")
	assert_false(r.get("ok", true))
	assert_eq(r.get("err", ""), BuildingManager.ERR_HOLD_LEVEL)


func test_enqueue_construction_fails_when_max_instances_reached() -> void:
	# HQ has max_instances=1, so building a second HQ should fail.
	var r: Dictionary = BuildingManager.enqueue_construction(&"hq_human", &"hq_2")
	assert_false(r.get("ok", true))
	assert_eq(r.get("err", ""), BuildingManager.ERR_MAX_INSTANCES)


func test_enqueue_construction_fails_when_queue_full() -> void:
	# HQ Lv1 → capacity 1. First job takes the only slot.
	var r1: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	assert_true(r1.get("ok", false))
	var r2: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_2")
	assert_false(r2.get("ok", true))
	assert_eq(r2.get("err", ""), BuildingManager.ERR_QUEUE_FULL)


func test_enqueue_construction_fails_atomically_on_insufficient_funds() -> void:
	GameState.resources["gold"] = 10  # Way less than farm_human Lv1 cost
	var r: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	assert_false(r.get("ok", true))
	assert_eq(r.get("err", ""), BuildingManager.ERR_INSUFFICIENT_FUNDS)
	assert_eq(GameState.resources["gold"], 10, "No partial deduction")


# ─── Enqueue upgrade ─────────────────────────────────────────────────────────

func test_enqueue_upgrade_fails_when_slot_not_found() -> void:
	var r: Dictionary = BuildingManager.enqueue_upgrade(&"nonexistent_slot")
	assert_false(r.get("ok", true))
	assert_eq(r.get("err", ""), BuildingManager.ERR_SLOT_NOT_FOUND)


func test_enqueue_upgrade_succeeds_for_existing_building() -> void:
	# Pre-build a farm at level 1.
	GameState.buildings["farm_1"] = {
		"slot_id": "farm_1",
		"building_id": "farm_human",
		"level": 1,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	var r: Dictionary = BuildingManager.enqueue_upgrade(&"farm_1")
	assert_true(r.get("ok", false), "Upgrade should succeed: %s" % r.get("err", ""))
	var job: ConstructionJob = BuildingManager._jobs[r.job_id] as ConstructionJob
	assert_eq(job.target_level, 2, "Target is Lv2 after upgrading from Lv1")


func test_enqueue_upgrade_fails_when_already_max_level() -> void:
	# farm_human typically max_level=5; force level to its max via lookup.
	var bd: BuildingData = load("res://resources/buildings/human/farm_human.tres") as BuildingData
	GameState.buildings["farm_1"] = {
		"slot_id": "farm_1",
		"building_id": "farm_human",
		"level": bd.max_level,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	var r: Dictionary = BuildingManager.enqueue_upgrade(&"farm_1")
	assert_false(r.get("ok", true))
	assert_eq(r.get("err", ""), BuildingManager.ERR_MAX_LEVEL)


func test_enqueue_upgrade_for_hq_does_not_block_on_self_hold_level() -> void:
	# HQ at Lv1 trying to upgrade to Lv2 must succeed (self-prereq exception).
	var r: Dictionary = BuildingManager.enqueue_upgrade(&"hq")
	assert_true(r.get("ok", false), "HQ self-upgrade should not block: %s" % r.get("err", ""))


# ─── Cancellation & refund ───────────────────────────────────────────────────

func test_cancel_job_refunds_50_percent() -> void:
	# Use modest gold (under default 1000-cap) so refund isn't capped away.
	GameState.resources["gold"] = 500
	GameState.resources["wood"] = 500
	var gold_before: int = int(GameState.resources["gold"])
	var r: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	assert_true(r.get("ok", false))
	var gold_after_spend: int = int(GameState.resources["gold"])
	var spent: int = gold_before - gold_after_spend

	var cancel_result: Dictionary = BuildingManager.cancel_job(r.job_id)
	assert_true(cancel_result.get("ok", false), "Cancel succeeds")
	var refund: Dictionary = cancel_result.get("refund", {})
	assert_eq(int(refund.get("gold", 0)), int(spent / 2.0), "50%% gold refund (spent=%d)" % spent)


func test_cancel_job_frees_queue_slot() -> void:
	var r: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	BuildingManager.cancel_job(r.job_id)
	assert_eq(BuildingManager.get_queue_used(), 0, "Slot freed")
	assert_true(BuildingManager.has_free_queue_slot(), "Free slot available again")


func test_cancel_unknown_job_returns_error() -> void:
	var r: Dictionary = BuildingManager.cancel_job(&"job_does_not_exist")
	assert_false(r.get("ok", true))
	assert_eq(r.get("err", ""), BuildingManager.ERR_JOB_NOT_FOUND)


# ─── Tick / completion ───────────────────────────────────────────────────────

func test_tick_advances_in_flight_jobs() -> void:
	BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	BuildingManager.tick(10.0)
	var jobs: Array = BuildingManager.get_all_jobs()
	assert_eq(jobs.size(), 1)
	var job: ConstructionJob = jobs[0]
	assert_almost_eq(job.elapsed_sec, 10.0, 0.001)


func test_tick_completes_job_when_duration_reached() -> void:
	var r: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	# Tick enough seconds to exceed any farm_human Lv1 build_time.
	BuildingManager.tick(100000.0)
	# Job should have been removed and farm written into GameState.buildings.
	assert_false(BuildingManager._jobs.has(r.job_id), "Job removed on completion")
	assert_true(GameState.buildings.has("farm_1"), "Farm written to GameState")
	assert_eq(int(GameState.buildings["farm_1"]["level"]), 1)


func test_completion_emits_construction_completed() -> void:
	BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	watch_signals(EventBus)
	BuildingManager.tick(100000.0)
	assert_signal_emitted(EventBus, "construction_completed")


func test_completion_emits_building_constructed_for_new_build() -> void:
	BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	watch_signals(EventBus)
	BuildingManager.tick(100000.0)
	assert_signal_emitted(EventBus, "building_constructed")


func test_completion_emits_building_upgraded_for_upgrade() -> void:
	GameState.buildings["farm_1"] = {
		"slot_id": "farm_1",
		"building_id": "farm_human",
		"level": 1,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	BuildingManager.enqueue_upgrade(&"farm_1")
	watch_signals(EventBus)
	BuildingManager.tick(100000.0)
	assert_signal_emitted(EventBus, "building_upgraded")


# ─── Queue slot unlock ───────────────────────────────────────────────────────

func test_hq_lv3_unlocks_second_queue_slot() -> void:
	assert_eq(BuildingManager.get_queue_capacity(), 1, "Pre: 1 slot")
	GameState.buildings["hq"]["level"] = 3
	BuildingManager._recompute_queue_capacity()
	assert_eq(BuildingManager.get_queue_capacity(), 2, "Post HQ Lv3: 2 slots")


func test_hq_lv5_unlocks_third_queue_slot() -> void:
	GameState.buildings["hq"]["level"] = 5
	BuildingManager._recompute_queue_capacity()
	assert_eq(BuildingManager.get_queue_capacity(), 3, "HQ Lv5: 3 slots")


func test_queue_slot_unlocked_signal_fires_on_capacity_increase() -> void:
	watch_signals(EventBus)
	GameState.buildings["hq"]["level"] = 3
	BuildingManager._recompute_queue_capacity()
	assert_signal_emitted(EventBus, "queue_slot_unlocked")


func test_building_upgraded_signal_for_hq_triggers_recapacity() -> void:
	# Simulate an HQ upgrade event arriving via EventBus (without going through
	# the manager). Manager listens and recomputes.
	GameState.buildings["hq"]["level"] = 3
	EventBus.building_upgraded.emit("hq_human", 3)
	assert_eq(BuildingManager.get_queue_capacity(), 2, "Capacity recomputed on signal")


# ─── Offline settlement ──────────────────────────────────────────────────────

func test_settle_offline_completes_jobs_with_enough_elapsed() -> void:
	BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	var completed: Array = BuildingManager.settle_offline(100000.0)
	assert_eq(completed.size(), 1, "1 job completed")
	assert_true(GameState.buildings.has("farm_1"), "Farm in GameState")


func test_settle_offline_partial_advance_leaves_job_in_flight() -> void:
	BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	# 1 second elapsed: well below any farm Lv1 build_time, so no completion.
	var completed: Array = BuildingManager.settle_offline(1.0)
	assert_eq(completed.size(), 0, "Nothing completed")
	assert_eq(BuildingManager.get_queue_used(), 1, "Job still active")


func test_settle_offline_no_jobs_returns_empty_array() -> void:
	var completed: Array = BuildingManager.settle_offline(1000.0)
	assert_eq(completed.size(), 0)


# ─── Save / load ─────────────────────────────────────────────────────────────

func test_to_dict_round_trip_preserves_jobs() -> void:
	BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	BuildingManager.tick(5.0)
	var snapshot: Dictionary = BuildingManager.to_dict()
	# Clear and re-load.
	for jid in BuildingManager._jobs.keys().duplicate():
		BuildingManager._jobs.erase(jid)
	for i in BuildingManager.MAX_QUEUE_SLOTS:
		BuildingManager._slot_to_job[i] = ""
	BuildingManager.from_dict(snapshot)
	assert_eq(BuildingManager.get_queue_used(), 1, "Job restored")
	var jobs: Array = BuildingManager.get_all_jobs()
	assert_almost_eq(jobs[0].elapsed_sec, 5.0, 0.01, "elapsed_sec preserved")


func test_to_dict_empty_when_no_jobs() -> void:
	var d: Dictionary = BuildingManager.to_dict()
	assert_eq((d.get("jobs", []) as Array).size(), 0, "No jobs in snapshot")


# ─── Pause handling ──────────────────────────────────────────────────────────

func test_pause_resume_records_paused_sec_on_active_jobs() -> void:
	BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	# Manually fire pause/resume signals (simulating TimeManager).
	EventBus.battle_paused.emit()
	# Sleep is unreliable in tests; instead, manipulate the internal state
	# to simulate "1 second passed during pause".
	BuildingManager._pause_started_unix = int(Time.get_unix_time_from_system()) - 1
	EventBus.battle_resumed.emit()
	var jobs: Array = BuildingManager.get_all_jobs()
	assert_gte(jobs[0].paused_sec, 1.0, "paused_sec >= 1 after resume")


# ─── Read API helpers ────────────────────────────────────────────────────────

func test_count_instances_includes_in_flight() -> void:
	# Build one farm, enqueue a second (max_instances=6).
	GameState.buildings["farm_1"] = {
		"slot_id": "farm_1",
		"building_id": "farm_human",
		"level": 1,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	GameState.buildings["hq"]["level"] = 3
	BuildingManager._recompute_queue_capacity()
	BuildingManager.enqueue_construction(&"farm_human", &"farm_2")
	assert_eq(BuildingManager.count_instances(&"farm_human"), 2,
		"Built (1) + in-flight (1) = 2 instances")


func test_get_all_jobs_returns_in_slot_order() -> void:
	GameState.buildings["hq"]["level"] = 3
	BuildingManager._recompute_queue_capacity()
	var r1: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_1")
	var r2: Dictionary = BuildingManager.enqueue_construction(&"farm_human", &"farm_2")
	var jobs: Array = BuildingManager.get_all_jobs()
	assert_eq(jobs.size(), 2)
	assert_eq(jobs[0].queue_slot, 0)
	assert_eq(jobs[1].queue_slot, 1)
