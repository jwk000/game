extends GutTest
##
## TrainingManager tests (T230b/T240).
##
## Covers: enqueue validation, per-barracks queue capacity (level×2 capped at 5),
## ticking only the head, completion + pop check, blocked_by_pop preserves
## job at head, retry on pop change, cancel + 50% refund, offline catch-up
## (single + multi-completion + pop block stop), save/load round-trip,
## reset_for_new_game, multi-barracks isolation.
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3.3 / §4 T230
##            docs/02-base-camp/README.md §2.2

var _saved_resources: Dictionary
var _saved_buildings: Dictionary
var _saved_pop_used: int


func before_each() -> void:
	_saved_resources = GameState.resources.duplicate(true)
	_saved_buildings = GameState.buildings.duplicate(true)
	_saved_pop_used = ResourceManager.population_used

	# Clean slate: HQ Lv3 + 1 farm Lv5 (20 pop cap) + 1 barracks Lv2.
	# 20-pop cap is enough for several h1 squires (2 pop each = 10 squires).
	GameState.buildings = {
		"hq": {
			"slot_id": "hq",
			"building_id": "hq_human",
			"level": 3,
			"stage": GameEnums.BuildingStage.NORMAL,
		},
		"farm_human_r1_c1": {
			"slot_id": "farm_human_r1_c1",
			"building_id": "farm_human",
			"level": 5,
			"stage": GameEnums.BuildingStage.NORMAL,
		},
		"barracks_human_r2_c2": {
			"slot_id": "barracks_human_r2_c2",
			"building_id": "barracks_human",
			"level": 2,
			"stage": GameEnums.BuildingStage.NORMAL,
		},
	}
	GameState.resources = {
		"gold": 1000,
		"wood": 500,
		"food": 0,
		"mana_crystal": 0,
		"special": 0,
	}
	ResourceManager.set_population_used(0)
	TrainingManager.reset_for_new_game()


func after_each() -> void:
	GameState.resources = _saved_resources
	GameState.buildings = _saved_buildings
	ResourceManager.set_population_used(_saved_pop_used)
	TrainingManager.reset_for_new_game()


# ─── Read API: capacity ───────────────────────────────────────────────────

func test_queue_capacity_is_level_times_two() -> void:
	# barracks Lv2 → cap = 4
	assert_eq(TrainingManager.get_queue_capacity(&"barracks_human_r2_c2"), 4,
		"Lv2 barracks should have capacity 4")


func test_queue_capacity_caps_at_five() -> void:
	# Lv5 barracks → 10, capped to 5 (GDD §2.2 hard cap).
	GameState.buildings["barracks_human_r2_c2"]["level"] = 5
	assert_eq(TrainingManager.get_queue_capacity(&"barracks_human_r2_c2"), 5,
		"Lv5 barracks queue cap clamped to 5")


func test_queue_capacity_zero_when_not_built() -> void:
	assert_eq(TrainingManager.get_queue_capacity(&"nonexistent_slot"), 0,
		"Unknown slot should have capacity 0")


func test_queue_capacity_zero_when_under_construction() -> void:
	GameState.buildings["barracks_human_r2_c2"]["stage"] = GameEnums.BuildingStage.UNDER_CONSTRUCTION
	assert_eq(TrainingManager.get_queue_capacity(&"barracks_human_r2_c2"), 0,
		"Under-construction barracks should report 0 capacity")


# ─── Enqueue: success path ────────────────────────────────────────────────

func test_enqueue_squire_succeeds() -> void:
	var gold_before: int = GameState.resources["gold"]
	var wood_before: int = GameState.resources["wood"]
	var result: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	assert_true(result["ok"], "Enqueue h1_squire should succeed; got err=%s" % result.get("err", ""))
	assert_eq(result["err"], TrainingManager.ERR_OK)
	assert_ne(String(result["job_id"]), "", "job_id should be set")
	# Cost deducted at enqueue (h1_squire = 60g/15w).
	assert_eq(GameState.resources["gold"], gold_before - 60, "gold deducted")
	assert_eq(GameState.resources["wood"], wood_before - 15, "wood deducted")
	# Queue length 1.
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 1)


func test_enqueue_emits_signal() -> void:
	watch_signals(EventBus)
	var result: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	assert_true(result["ok"])
	assert_signal_emitted(EventBus, "training_enqueued",
		"Should emit training_enqueued on success")


# ─── Enqueue: validation ──────────────────────────────────────────────────

func test_enqueue_unknown_unit_fails() -> void:
	var result: Dictionary = TrainingManager.enqueue_training(&"zz_bogus", &"barracks_human_r2_c2")
	assert_false(result["ok"])
	assert_eq(result["err"], TrainingManager.ERR_UNKNOWN_UNIT)


func test_enqueue_unknown_building_fails() -> void:
	var result: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"nonexistent")
	assert_false(result["ok"])
	assert_eq(result["err"], TrainingManager.ERR_BUILDING_NOT_BUILT)


func test_enqueue_under_construction_fails() -> void:
	GameState.buildings["barracks_human_r2_c2"]["stage"] = GameEnums.BuildingStage.UNDER_CONSTRUCTION
	var result: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	assert_false(result["ok"])
	assert_eq(result["err"], TrainingManager.ERR_BUILDING_NOT_READY)


func test_enqueue_wrong_building_fails() -> void:
	# h3_field_priest is trained_at = "sanctuary", not "barracks".
	var result: Dictionary = TrainingManager.enqueue_training(&"h3_field_priest", &"barracks_human_r2_c2")
	assert_false(result["ok"])
	assert_eq(result["err"], TrainingManager.ERR_WRONG_BUILDING)


func test_enqueue_queue_full_fails() -> void:
	# barracks Lv2 → cap 4. Fill it.
	for i in 4:
		var r: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
		assert_true(r["ok"], "Fill #%d should succeed" % i)
	var fifth: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	assert_false(fifth["ok"], "5th enqueue should fail (cap=4)")
	assert_eq(fifth["err"], TrainingManager.ERR_QUEUE_FULL)


func test_enqueue_insufficient_funds_fails() -> void:
	GameState.resources["gold"] = 10  # not enough for h1_squire (60g)
	var result: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	assert_false(result["ok"])
	assert_eq(result["err"], TrainingManager.ERR_INSUFFICIENT_FUNDS)


func test_enqueue_failure_does_not_charge() -> void:
	GameState.resources["gold"] = 10
	var gold_before: int = GameState.resources["gold"]
	var wood_before: int = GameState.resources["wood"]
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	assert_eq(GameState.resources["gold"], gold_before, "gold not changed on failure")
	assert_eq(GameState.resources["wood"], wood_before, "wood not changed on failure")


# ─── Tick + completion ────────────────────────────────────────────────────

func test_tick_advances_only_head() -> void:
	# Enqueue 2 h1_squires (both 18s training).
	var r1: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	var r2: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	assert_true(r1["ok"] and r2["ok"])

	TrainingManager.tick(5.0)

	var queue: Array = TrainingManager.get_queue(&"barracks_human_r2_c2")
	assert_eq(queue.size(), 2, "Both jobs still in queue after 5s")
	assert_almost_eq((queue[0] as TrainingJob).elapsed_sec, 5.0, 0.01,
		"Head advanced to 5s")
	assert_eq((queue[1] as TrainingJob).elapsed_sec, 0.0,
		"Tail still at 0s — only head ticks")


func test_completion_consumes_population() -> void:
	var pop_before: int = ResourceManager.population_used
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	# h1_squire build_time = 18s, pop = 2.
	TrainingManager.tick(20.0)  # over-tick to ensure completion
	assert_eq(ResourceManager.population_used, pop_before + 2,
		"Completion should consume 2 pop")
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 0,
		"Queue empty after completion")


func test_completion_emits_signal() -> void:
	watch_signals(EventBus)
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.tick(20.0)
	assert_signal_emitted(EventBus, "training_completed")


func test_head_completes_then_next_advances() -> void:
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	# 18s completes #1; remaining budget should NOT roll into #2 in real-time
	# tick (only settle_offline rolls). Real-time tick = #2 stays at 0.
	TrainingManager.tick(20.0)
	var queue: Array = TrainingManager.get_queue(&"barracks_human_r2_c2")
	assert_eq(queue.size(), 1, "One job left after head completion")
	assert_eq((queue[0] as TrainingJob).queue_index, 0,
		"Survivor reindexed to head (idx=0)")


# ─── Pop block / unblock ──────────────────────────────────────────────────

func test_completion_blocked_when_pop_full() -> void:
	# Set pop to 19 of 20-cap; h1_squire needs 2 → 21 > 20 → block.
	ResourceManager.set_population_used(19)
	watch_signals(EventBus)
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.tick(20.0)
	# Job should still be at head, blocked.
	var queue: Array = TrainingManager.get_queue(&"barracks_human_r2_c2")
	assert_eq(queue.size(), 1, "Blocked job preserved at head")
	assert_true((queue[0] as TrainingJob).blocked_by_pop,
		"Head should be flagged blocked_by_pop")
	assert_signal_emitted(EventBus, "training_blocked_by_pop")
	# Pop NOT consumed.
	assert_eq(ResourceManager.population_used, 19, "Pop unchanged when blocked")


func test_blocked_head_completes_when_pop_freed() -> void:
	ResourceManager.set_population_used(19)
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.tick(20.0)
	# Free pop.
	ResourceManager.set_population_used(0)
	# Tick again — should auto-complete.
	TrainingManager.tick(0.1)
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 0,
		"Blocked job should drain when pop freed")
	assert_eq(ResourceManager.population_used, 2, "Pop now consumed (2 for squire)")


# ─── Cancel ───────────────────────────────────────────────────────────────

func test_cancel_refunds_50_percent() -> void:
	var enq: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	assert_true(enq["ok"])
	var gold_before: int = GameState.resources["gold"]
	var wood_before: int = GameState.resources["wood"]

	var cancel_result: Dictionary = TrainingManager.cancel_job(enq["job_id"])
	assert_true(cancel_result["ok"])
	# h1_squire = 60g/15w → refund 30g/8w (rounded up by ResourceManager.refund).
	# Just verify SOMETHING was refunded and within expected range.
	var gold_back: int = GameState.resources["gold"] - gold_before
	var wood_back: int = GameState.resources["wood"] - wood_before
	assert_between(gold_back, 28, 32, "~50%% gold refund (got %d)" % gold_back)
	assert_between(wood_back, 7, 9, "~50%% wood refund (got %d)" % wood_back)


func test_cancel_unknown_job_fails() -> void:
	var result: Dictionary = TrainingManager.cancel_job(&"bogus_job_id")
	assert_false(result["ok"])
	assert_eq(result["err"], TrainingManager.ERR_JOB_NOT_FOUND)


func test_cancel_compacts_queue_indices() -> void:
	var r1: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	var r2: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	var r3: Dictionary = TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	# Cancel middle.
	TrainingManager.cancel_job(r2["job_id"])
	var queue: Array = TrainingManager.get_queue(&"barracks_human_r2_c2")
	assert_eq(queue.size(), 2)
	assert_eq((queue[0] as TrainingJob).queue_index, 0)
	assert_eq((queue[1] as TrainingJob).queue_index, 1,
		"Indices compacted after middle cancel")


# ─── Multi-barracks isolation ─────────────────────────────────────────────

func test_multiple_barracks_have_independent_queues() -> void:
	GameState.buildings["barracks_human_r4_c4"] = {
		"slot_id": "barracks_human_r4_c4",
		"building_id": "barracks_human",
		"level": 1,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r4_c4")
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 1)
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r4_c4"), 1)


func test_multi_barracks_tick_in_parallel() -> void:
	GameState.buildings["barracks_human_r4_c4"] = {
		"slot_id": "barracks_human_r4_c4",
		"building_id": "barracks_human",
		"level": 1,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r4_c4")
	TrainingManager.tick(20.0)
	# Both should have completed (both have only 18s of work).
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 0)
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r4_c4"), 0)
	# 2 squires × 2 pop = 4 total.
	assert_eq(ResourceManager.population_used, 4)


# ─── Sanctuary / cross-building gating ────────────────────────────────────

func test_priest_can_train_at_arcane_sanctum() -> void:
	GameState.buildings["arcane_sanctum_human_r3_c3"] = {
		"slot_id": "arcane_sanctum_human_r3_c3",
		"building_id": "arcane_sanctum_human",
		"level": 1,
		"stage": GameEnums.BuildingStage.NORMAL,
	}
	var r: Dictionary = TrainingManager.enqueue_training(
		&"h3_field_priest", &"arcane_sanctum_human_r3_c3"
	)
	assert_true(r["ok"], "Priest should train at sanctum; err=%s" % r.get("err", ""))


# ─── Offline catch-up ─────────────────────────────────────────────────────

func test_settle_offline_zero_elapsed_no_op() -> void:
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	var completed: Array = TrainingManager.settle_offline(0.0)
	assert_eq(completed.size(), 0)
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 1)


func test_settle_offline_completes_one() -> void:
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	var completed: Array = TrainingManager.settle_offline(20.0)  # > 18s
	assert_eq(completed.size(), 1, "One squire completed")
	assert_eq(completed[0]["unit_id"], "h1_squire")
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 0)
	assert_eq(ResourceManager.population_used, 2)


func test_settle_offline_chains_completions() -> void:
	# 3 squires = 3 × 18 = 54s. Budget 60s → all 3 done.
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	var completed: Array = TrainingManager.settle_offline(60.0)
	assert_eq(completed.size(), 3, "All 3 squires completed")
	assert_eq(ResourceManager.population_used, 6)


func test_settle_offline_stops_at_pop_block() -> void:
	# Pop almost full: 18 of 20. Two squires queued (each 2 pop).
	# First completes (18+2=20 ≤ 20). Second blocks (20+2=22 > 20).
	ResourceManager.set_population_used(18)
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	var completed: Array = TrainingManager.settle_offline(100.0)
	assert_eq(completed.size(), 1, "Only first should complete; second blocks")
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 1,
		"Second squire still in queue (blocked)")
	var head: TrainingJob = (TrainingManager.get_queue(&"barracks_human_r2_c2")[0]) as TrainingJob
	assert_true(head.blocked_by_pop, "Head should be flagged blocked")


func test_settle_offline_partial_progress() -> void:
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.settle_offline(10.0)  # < 18s
	var queue: Array = TrainingManager.get_queue(&"barracks_human_r2_c2")
	assert_eq(queue.size(), 1)
	assert_almost_eq((queue[0] as TrainingJob).elapsed_sec, 10.0, 0.01)


# ─── Save / load round-trip ───────────────────────────────────────────────

func test_to_dict_includes_queues() -> void:
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	var snapshot: Dictionary = TrainingManager.to_dict()
	assert_true(snapshot.has("queues"))
	assert_true(snapshot["queues"].has("barracks_human_r2_c2"))
	assert_eq(snapshot["queues"]["barracks_human_r2_c2"].size(), 1)


func test_from_dict_round_trip() -> void:
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.tick(5.0)
	var snapshot: Dictionary = TrainingManager.to_dict()
	# Reset and reload.
	TrainingManager.reset_for_new_game()
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 0)
	TrainingManager.from_dict(snapshot)
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 1)
	var queue: Array = TrainingManager.get_queue(&"barracks_human_r2_c2")
	assert_almost_eq((queue[0] as TrainingJob).elapsed_sec, 5.0, 0.01,
		"Elapsed time preserved through save/load")


func test_reset_for_new_game_clears_queues() -> void:
	TrainingManager.enqueue_training(&"h1_squire", &"barracks_human_r2_c2")
	TrainingManager.reset_for_new_game()
	assert_eq(TrainingManager.get_queue_used(&"barracks_human_r2_c2"), 0)
	assert_eq(TrainingManager.get_all_jobs().size(), 0)


# ─── TrainingJob class itself ─────────────────────────────────────────────

func test_training_job_progress_math() -> void:
	var job: TrainingJob = TrainingJob.new()
	job.duration_sec = 20.0
	job.elapsed_sec = 5.0
	assert_almost_eq(job.progress(), 0.25, 0.001)
	assert_almost_eq(job.remaining_sec(), 15.0, 0.001)
	assert_false(job.is_complete())


func test_training_job_complete_at_duration() -> void:
	var job: TrainingJob = TrainingJob.new()
	job.duration_sec = 10.0
	job.advance(15.0)  # over-advance
	assert_eq(job.elapsed_sec, 10.0, "Elapsed clamped to duration")
	assert_true(job.is_complete())


func test_training_job_to_from_dict_preserves_state() -> void:
	var job: TrainingJob = TrainingJob.new()
	job.job_id = &"tjob_test_0001"
	job.unit_id = &"h1_squire"
	job.building_slot_id = &"barracks_human_r1_c1"
	job.queue_index = 2
	job.start_unix = 1700000000
	job.duration_sec = 18.0
	job.elapsed_sec = 12.5
	job.paused_sec = 3.0
	job.blocked_by_pop = true
	job.cost_gold = 60
	job.cost_wood = 15
	job.population_cost = 2
	var data: Dictionary = job.to_dict()
	var restored: TrainingJob = TrainingJob.from_dict(data)
	assert_eq(String(restored.job_id), "tjob_test_0001")
	assert_eq(String(restored.unit_id), "h1_squire")
	assert_eq(restored.queue_index, 2)
	assert_almost_eq(restored.elapsed_sec, 12.5, 0.001)
	assert_eq(restored.blocked_by_pop, true)
	assert_eq(restored.cost_gold, 60)
	assert_eq(restored.population_cost, 2)


# ─── Helpers for between-range asserts ────────────────────────────────────

func assert_between(actual: int, lo: int, hi: int, msg: String = "") -> void:
	assert_true(actual >= lo and actual <= hi,
		"%s — expected [%d,%d], got %d" % [msg, lo, hi, actual])
