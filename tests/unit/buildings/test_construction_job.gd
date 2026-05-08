extends GutTest
##
## T221.10 - Verifies ConstructionJob (RefCounted runtime data class).
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3.2, §4 T221
##            scripts/buildings/construction_job.gd


func _make_job(duration: float = 60.0) -> ConstructionJob:
	var j: ConstructionJob = ConstructionJob.new()
	j.job_id = &"job_test_0001"
	j.building_id = &"farm_human"
	j.queue_slot = 0
	j.target_level = 1
	j.start_unix = 1234567890
	j.duration_sec = duration
	return j


func test_progress_returns_zero_before_advance() -> void:
	var j: ConstructionJob = _make_job(60.0)
	assert_eq(j.progress(), 0.0, "Fresh job has zero progress")


func test_progress_clamps_to_one_when_complete() -> void:
	var j: ConstructionJob = _make_job(60.0)
	j.advance(120.0)  # Over-advance
	assert_eq(j.progress(), 1.0, "Progress clamps to 1.0")
	assert_eq(j.elapsed_sec, 60.0, "elapsed_sec clamps to duration")


func test_progress_mid_job() -> void:
	var j: ConstructionJob = _make_job(60.0)
	j.advance(15.0)
	assert_almost_eq(j.progress(), 0.25, 0.001, "Quarter done")
	assert_almost_eq(j.remaining_sec(), 45.0, 0.001, "45 seconds remain")


func test_advance_ignores_zero_or_negative_delta() -> void:
	var j: ConstructionJob = _make_job(60.0)
	j.advance(10.0)
	j.advance(0.0)
	j.advance(-5.0)
	assert_eq(j.elapsed_sec, 10.0, "Negative/zero delta is no-op")


func test_is_complete_false_until_full_duration() -> void:
	var j: ConstructionJob = _make_job(60.0)
	j.advance(59.99)
	assert_false(j.is_complete(), "Not yet complete")
	j.advance(0.02)
	assert_true(j.is_complete(), "Complete after exceeding duration")


func test_record_pause_accumulates() -> void:
	var j: ConstructionJob = _make_job(60.0)
	j.record_pause(5.0)
	j.record_pause(7.5)
	j.record_pause(-3.0)  # Negative ignored
	assert_almost_eq(j.paused_sec, 12.5, 0.001, "Accumulated pause time")


func test_zero_duration_job_is_immediately_complete() -> void:
	var j: ConstructionJob = _make_job(0.0)
	assert_eq(j.progress(), 1.0, "Zero-duration job reports complete")
	assert_true(j.is_complete(), "is_complete with zero duration")


func test_to_dict_round_trip() -> void:
	var j: ConstructionJob = _make_job(60.0)
	j.advance(20.0)
	j.record_pause(3.0)
	var d: Dictionary = j.to_dict()
	var restored: ConstructionJob = ConstructionJob.from_dict(d)
	assert_eq(String(restored.job_id), String(j.job_id))
	assert_eq(String(restored.building_id), String(j.building_id))
	assert_eq(restored.queue_slot, j.queue_slot)
	assert_eq(restored.target_level, j.target_level)
	assert_eq(restored.start_unix, j.start_unix)
	assert_almost_eq(restored.duration_sec, j.duration_sec, 0.001)
	assert_almost_eq(restored.elapsed_sec, j.elapsed_sec, 0.001)
	assert_almost_eq(restored.paused_sec, j.paused_sec, 0.001)


func test_generate_job_id_is_unique_enough() -> void:
	# Two consecutive generations should differ (same second OK due to RNG suffix
	# variance is 1/10000 chance of collision; we accept that for a placeholder
	# single-player save).
	var seen: Dictionary = {}
	for i in 50:
		var id: StringName = ConstructionJob.generate_job_id()
		seen[String(id)] = true
	# 50 IDs in a tight loop: tolerate up to a couple collisions; assert >40 unique.
	assert_gte(seen.size(), 40, "Expect mostly-unique job IDs (>40 of 50)")
