class_name TrainingJob
extends RefCounted
##
## TrainingJob - Runtime data for a single in-flight unit training order.
##
## Owned by TrainingManager. RefCounted (no scene tree presence).
##
## Lifecycle:
##   1. created and registered in a per-barracks queue → emit training_enqueued
##      (resource cost is deducted at enqueue per GDD §2.2)
##   2. only the HEAD of each queue advances each tick; tail jobs wait passively
##   3. when head reaches duration_sec → TrainingManager checks pop cap:
##        - pop OK     → adjust population_used, dequeue, emit training_completed
##        - pop FULL   → set blocked_by_pop=true, emit training_blocked_by_pop,
##                       leave job at head; retried whenever pop frees
##   4. cancelled mid-flight → 50% refund, queue compacts, emit training_cancelled
##
## Pause handling: TrainingManager._process gates on TimeManager.is_paused().
## paused_sec is informational only.
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3.3 (data contract)
##                                              §4 T230 (lifecycle + DoD)
##            docs/02-base-camp/README.md       §2.2 (queue rules + 2× buffer)


# ─── Identity ────────────────────────────────────────────────────────────────
var job_id: StringName = &""
var unit_id: StringName = &""
## slot_id of the producing barracks/altar/sanctum (e.g. "barracks_human_r3_c2").
var building_slot_id: StringName = &""
## 0-indexed position within its barracks queue (0 = head = currently training).
## Updated by TrainingManager on enqueue/complete/cancel/load.
var queue_index: int = 0

# ─── Timing ──────────────────────────────────────────────────────────────────
## Wall-clock unix at enqueue (for offline catch-up + telemetry).
var start_unix: int = 0
## Frozen training time for this unit (UnitData.build_time_sec at enqueue).
var duration_sec: float = 0.0
## Elapsed active training time. Only ticks while job is at queue head.
var elapsed_sec: float = 0.0
## Total time spent paused (informational only).
var paused_sec: float = 0.0

# ─── State ───────────────────────────────────────────────────────────────────
## Set true when training finished but pop_cap full at completion time.
## Job stays at head; TrainingManager retries on next tick after pop change.
var blocked_by_pop: bool = false

# ─── Cached cost (for refund at cancel) ──────────────────────────────────────
## Cost paid at enqueue. Refund at cancel = 50% of this.
var cost_gold: int = 0
var cost_wood: int = 0
## Population cost (consumed only at successful completion).
var population_cost: int = 1


# ─── Construction ────────────────────────────────────────────────────────────

## Generate a unique-ish job_id ("tjob_{unix}_{rand4}").
## Distinct prefix from ConstructionJob ("job_") to keep save logs readable.
static func generate_job_id() -> StringName:
	var unix: int = int(Time.get_unix_time_from_system())
	var rand_suffix: int = randi() % 10000
	return StringName("tjob_%d_%04d" % [unix, rand_suffix])


# ─── Progress / State ────────────────────────────────────────────────────────

## Progress in [0.0, 1.0]. Returns 1.0 when complete.
func progress() -> float:
	if duration_sec <= 0.0:
		return 1.0
	return clampf(elapsed_sec / duration_sec, 0.0, 1.0)


## Remaining seconds of active training time. Returns 0.0 when complete.
func remaining_sec() -> float:
	return maxf(0.0, duration_sec - elapsed_sec)


## True once elapsed_sec >= duration_sec (regardless of pop block status).
func is_complete() -> bool:
	return elapsed_sec >= duration_sec


## Advance elapsed_sec by delta seconds (caller decides whether to skip).
## TrainingManager only calls this on the head of each queue.
func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	elapsed_sec = minf(duration_sec, elapsed_sec + delta)


## Mark a paused window (informational only).
func record_pause(delta: float) -> void:
	if delta <= 0.0:
		return
	paused_sec += delta


# ─── Serialization ───────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	return {
		"job_id": String(job_id),
		"unit_id": String(unit_id),
		"building_slot_id": String(building_slot_id),
		"queue_index": queue_index,
		"start_unix": start_unix,
		"duration_sec": duration_sec,
		"elapsed_sec": elapsed_sec,
		"paused_sec": paused_sec,
		"blocked_by_pop": blocked_by_pop,
		"cost_gold": cost_gold,
		"cost_wood": cost_wood,
		"population_cost": population_cost,
	}


static func from_dict(data: Dictionary) -> TrainingJob:
	var job: TrainingJob = TrainingJob.new()
	job.job_id = StringName(String(data.get("job_id", "")))
	job.unit_id = StringName(String(data.get("unit_id", "")))
	job.building_slot_id = StringName(String(data.get("building_slot_id", "")))
	job.queue_index = int(data.get("queue_index", 0))
	job.start_unix = int(data.get("start_unix", 0))
	job.duration_sec = float(data.get("duration_sec", 0.0))
	job.elapsed_sec = float(data.get("elapsed_sec", 0.0))
	job.paused_sec = float(data.get("paused_sec", 0.0))
	job.blocked_by_pop = bool(data.get("blocked_by_pop", false))
	job.cost_gold = int(data.get("cost_gold", 0))
	job.cost_wood = int(data.get("cost_wood", 0))
	job.population_cost = int(data.get("population_cost", 1))
	return job


func _to_string() -> String:
	var blocked: String = " [BLOCKED]" if blocked_by_pop else ""
	return "TrainingJob[%s %s@%s idx=%d %.1f/%.1fs%s]" % [
		job_id, unit_id, building_slot_id, queue_index,
		elapsed_sec, duration_sec, blocked,
	]
