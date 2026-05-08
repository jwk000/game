class_name ConstructionJob
extends RefCounted
##
## ConstructionJob - Runtime data for a single in-flight build/upgrade.
##
## Owned by BuildingManager. RefCounted (no scene tree presence).
##
## Lifecycle:
##   1. created and registered → emit construction_enqueued
##   2. tick() advances elapsed_sec until elapsed_sec >= duration_sec
##   3. mark completed → BuildingManager applies effect + emits construction_completed
##                       and either building_constructed (level 1) or building_upgraded (level >= 2)
##   4. cancelled mid-flight → BuildingManager removes + emits construction_cancelled with 50% refund
##
## Pause handling:
##   - elapsed_sec only advances when game NOT paused (BuildingManager handles).
##   - paused_sec is purely informational (book-keeping for offline diff debugging /
##     future telemetry); the canonical "is this done?" check uses elapsed_sec only.
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3.2 (data contract)
##                                              §4 T221 (lifecycle + DoD)


# ─── Identity ────────────────────────────────────────────────────────────────
var job_id: StringName = &""
var building_id: StringName = &""
## queue_slot is 0-indexed (0..2). EventBus signals carry this verbatim.
var queue_slot: int = 0

# ─── Target (level being constructed/upgraded TO) ────────────────────────────
## 1 = first-time construction (NEW building); >= 2 = upgrade.
var target_level: int = 1

# ─── Timing ──────────────────────────────────────────────────────────────────
## Wall-clock unix when this job was enqueued (for offline catch-up diffs).
var start_unix: int = 0
## Total build/upgrade time required at this level (frozen at enqueue).
var duration_sec: float = 0.0
## Elapsed active build time (excludes pause windows). Authoritative progress source.
var elapsed_sec: float = 0.0
## Total time spent paused so far (informational only).
var paused_sec: float = 0.0


# ─── Construction ────────────────────────────────────────────────────────────

## Generate a unique-ish job_id ("job_{unix}_{rand4}").
## Uniqueness is "good enough" for a single-player local game; collisions
## would require two enqueues in the same second AND identical 4-digit RNG.
static func generate_job_id() -> StringName:
	var unix: int = int(Time.get_unix_time_from_system())
	var rand_suffix: int = randi() % 10000
	return StringName("job_%d_%04d" % [unix, rand_suffix])


# ─── Progress / State ────────────────────────────────────────────────────────

## Progress in [0.0, 1.0]. Returns 1.0 when complete.
func progress() -> float:
	if duration_sec <= 0.0:
		return 1.0
	return clampf(elapsed_sec / duration_sec, 0.0, 1.0)


## Remaining seconds of active build time. Returns 0.0 when complete.
func remaining_sec() -> float:
	return maxf(0.0, duration_sec - elapsed_sec)


## True once elapsed_sec >= duration_sec.
func is_complete() -> bool:
	return elapsed_sec >= duration_sec


## Advance elapsed_sec by delta (seconds). Caller (BuildingManager) is
## responsible for skipping ticks during pause + applying time scale.
func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	elapsed_sec = minf(duration_sec, elapsed_sec + delta)


## Mark a paused window of `delta` seconds (informational only).
func record_pause(delta: float) -> void:
	if delta <= 0.0:
		return
	paused_sec += delta


# ─── Serialization ───────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	return {
		"job_id": String(job_id),
		"building_id": String(building_id),
		"queue_slot": queue_slot,
		"target_level": target_level,
		"start_unix": start_unix,
		"duration_sec": duration_sec,
		"elapsed_sec": elapsed_sec,
		"paused_sec": paused_sec,
	}


static func from_dict(data: Dictionary) -> ConstructionJob:
	var job: ConstructionJob = ConstructionJob.new()
	job.job_id = StringName(String(data.get("job_id", "")))
	job.building_id = StringName(String(data.get("building_id", "")))
	job.queue_slot = int(data.get("queue_slot", 0))
	job.target_level = int(data.get("target_level", 1))
	job.start_unix = int(data.get("start_unix", 0))
	job.duration_sec = float(data.get("duration_sec", 0.0))
	job.elapsed_sec = float(data.get("elapsed_sec", 0.0))
	job.paused_sec = float(data.get("paused_sec", 0.0))
	return job


func _to_string() -> String:
	return "ConstructionJob[%s %s→Lv%d slot=%d %.1f/%.1fs]" % [
		job_id, building_id, target_level, queue_slot, elapsed_sec, duration_sec,
	]
