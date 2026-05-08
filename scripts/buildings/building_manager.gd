extends Node
##
## BuildingManager (Autoload) - Manages the construction/upgrade queue and
## the live state of all buildings in the player's main base.
##
## Responsibilities:
##   - Track up to 3 simultaneous queue slots (1 by default; +1 at HQ Lv3, +1 at HQ Lv5).
##   - Validate enqueue requests (max_instances, hold_level prereq, slot occupancy,
##     queue capacity, resource cost via ResourceManager).
##   - Tick all in-flight ConstructionJobs each frame (skipping pause windows).
##   - On completion: write to GameState.buildings + emit construction_completed
##     and either building_constructed (level==1) or building_upgraded (level>=2).
##   - On cancel: 50% refund through ResourceManager + emit construction_cancelled.
##   - Settle offline progress in one shot (settle_offline).
##   - Serialize active jobs to/from save game.
##
## State model (GameState.buildings):
##   {
##     "hq":           {"slot_id": "hq",           "building_id": "hq_human",       "level": 1, "stage": NORMAL},
##     "farm_1":       {"slot_id": "farm_1",       "building_id": "farm_human",     "level": 2, "stage": NORMAL},
##     "gold_mine_1":  {"slot_id": "gold_mine_1",  "building_id": "goldmine_human", "level": 1, "stage": CONSTRUCTING},
##     ...
##   }
##   Key = slot_id. Each slot holds at most one building.
##
## NEW game bootstrap: HQ at slot "hq" with level 1 is auto-created on first init
## (before save load) so the player always has a base to grow from.
##
## Reference: docs/02-base-camp/dev-plan-m2.md §4 T221, §3.2/§3.4/§3.5
##            docs/02-base-camp/README.md §2.2 (queue rules)


# ─── Constants ───────────────────────────────────────────────────────────────

## Canonical slot_id for the (singleton) Hold/HQ building.
const HQ_SLOT_ID: StringName = &"hq"

## Default starting building_id for new game (race-aware lookup deferred).
const DEFAULT_HQ_BUILDING_ID: StringName = &"hq_human"

## Queue slot capacity by HQ level (per GDD §2.2).
##   HQ Lv1-2: 1 slot
##   HQ Lv3-4: 2 slots
##   HQ Lv5+:  3 slots
const HQ_LEVEL_TO_QUEUE_SLOTS: Dictionary = {
	1: 1,
	2: 1,
	3: 2,
	4: 2,
	5: 3,
	6: 3,
	7: 3,
	8: 3,
}

const MAX_QUEUE_SLOTS: int = 3


# ─── Error codes (returned from enqueue_*) ──────────────────────────────────

const ERR_OK: String = "ok"
const ERR_UNKNOWN_BUILDING: String = "unknown_building"
const ERR_SLOT_OCCUPIED: String = "slot_occupied"
const ERR_SLOT_NOT_FOUND: String = "slot_not_found"
const ERR_NOT_CONSTRUCTING: String = "not_constructing"
const ERR_HOLD_LEVEL: String = "hold_level_too_low"
const ERR_QUEUE_FULL: String = "queue_full"
const ERR_INSUFFICIENT_FUNDS: String = "insufficient_funds"
const ERR_MAX_INSTANCES: String = "max_instances_reached"
const ERR_MAX_LEVEL: String = "already_max_level"
const ERR_JOB_NOT_FOUND: String = "job_not_found"


# ─── State ──────────────────────────────────────────────────────────────────

## All in-flight construction jobs, keyed by job_id.
var _jobs: Dictionary = {}  # StringName -> ConstructionJob

## Maps queue_slot index (0..2) to job_id currently occupying it (or "" if free).
var _slot_to_job: PackedStringArray = PackedStringArray()

## Cached current queue capacity (1..3). Updated by _recompute_queue_capacity().
var _queue_capacity: int = 1


# ─── Lifecycle ──────────────────────────────────────────────────────────────

func _ready() -> void:
	# Seed slot table (3 slots, only first is initially active per HQ Lv1 → 1 slot).
	_slot_to_job.resize(MAX_QUEUE_SLOTS)
	for i in MAX_QUEUE_SLOTS:
		_slot_to_job[i] = ""

	# Listen for HQ upgrades so we can auto-unlock queue slots.
	if not EventBus.building_upgraded.is_connected(_on_building_upgraded):
		EventBus.building_upgraded.connect(_on_building_upgraded)

	# Listen for pause/resume to track paused_sec on jobs.
	if not EventBus.battle_paused.is_connected(_on_battle_paused):
		EventBus.battle_paused.connect(_on_battle_paused)
	if not EventBus.battle_resumed.is_connected(_on_battle_resumed):
		EventBus.battle_resumed.connect(_on_battle_resumed)

	# Bootstrap: ensure player always has an HQ to grow from.
	_ensure_hq_seeded()
	_recompute_queue_capacity()

	print("[BuildingManager] Initialized. HQ Lv%d, queue capacity=%d." % [
		get_hq_level(), _queue_capacity,
	])


func _process(delta: float) -> void:
	# Skip while paused (TimeManager flips Engine.time_scale to 0 → delta becomes 0
	# anyway, but we also short-circuit defensively).
	if TimeManager and TimeManager.is_paused():
		return
	if _jobs.is_empty():
		return
	tick(delta)


# ─── Public Read API ─────────────────────────────────────────────────────────

## Current HQ level. Returns 0 if HQ doesn't exist (shouldn't happen post-bootstrap).
func get_hq_level() -> int:
	if not GameState.buildings.has(String(HQ_SLOT_ID)):
		return 0
	return int(GameState.buildings[String(HQ_SLOT_ID)].get("level", 0))


## Maximum simultaneous queue slots (1..3) given current HQ level.
func get_queue_capacity() -> int:
	return _queue_capacity


## Number of currently-occupied queue slots.
func get_queue_used() -> int:
	var n: int = 0
	for s in _slot_to_job:
		if s != "":
			n += 1
	return n


## True if any free slot exists (within current capacity).
func has_free_queue_slot() -> bool:
	return _find_free_queue_slot() >= 0


## Get the active ConstructionJob in a specific queue slot (0..2). Null if free.
func get_job_in_slot(queue_slot: int) -> ConstructionJob:
	if queue_slot < 0 or queue_slot >= MAX_QUEUE_SLOTS:
		return null
	var job_id: String = _slot_to_job[queue_slot]
	if job_id == "":
		return null
	return _jobs.get(StringName(job_id), null) as ConstructionJob


## All active jobs as a stable-ordered Array (sorted by queue_slot).
func get_all_jobs() -> Array:
	var out: Array = []
	for slot in MAX_QUEUE_SLOTS:
		var job_id: String = _slot_to_job[slot]
		if job_id == "":
			continue
		var job: ConstructionJob = _jobs.get(StringName(job_id), null) as ConstructionJob
		if job != null:
			out.append(job)
	return out


## Count how many built instances of `building_id` exist in GameState.buildings,
## INCLUDING any in-flight job (so max_instances cap is respected pre-completion).
func count_instances(building_id: StringName) -> int:
	var bid: String = String(building_id)
	var n: int = 0
	for slot_key in GameState.buildings.keys():
		var entry: Dictionary = GameState.buildings[slot_key]
		if String(entry.get("building_id", "")) == bid:
			n += 1
	# Include in-flight first-time constructions (target_level==1) not yet committed.
	for job in get_all_jobs():
		if String(job.building_id) == bid and job.target_level == 1:
			n += 1
	return n


## True if `slot_id` is currently occupied (built or in-flight).
func is_slot_occupied(slot_id: StringName) -> bool:
	if GameState.buildings.has(String(slot_id)):
		return true
	for job in get_all_jobs():
		if _slot_for_job(job) == slot_id:
			return true
	return false


# ─── Public Mutators ─────────────────────────────────────────────────────────

## Enqueue a brand-new build at `slot_id`. Returns Dict with at least:
##   {"ok": bool, "err": String, "job_id": StringName}
## On success: deducts cost, creates job, occupies queue slot, emits
## construction_enqueued.
func enqueue_construction(building_id: StringName, slot_id: StringName) -> Dictionary:
	# Validate building exists.
	var bd: BuildingData = _load_building_data(String(building_id))
	if bd == null:
		return _err(ERR_UNKNOWN_BUILDING)

	# Validate slot is free.
	if is_slot_occupied(slot_id):
		return _err(ERR_SLOT_OCCUPIED)

	# Validate hold level.
	var hold_level: int = get_hq_level()
	if hold_level < bd.unlock_at_hold_level:
		return _err(ERR_HOLD_LEVEL)

	# Validate max instances.
	if count_instances(building_id) >= bd.max_instances:
		return _err(ERR_MAX_INSTANCES)

	# Validate queue capacity.
	var queue_slot: int = _find_free_queue_slot()
	if queue_slot < 0:
		return _err(ERR_QUEUE_FULL)

	# Validate + deduct cost (level 1).
	var cost: Dictionary = _cost_for_level(bd, 1)
	if not ResourceManager.try_spend(cost):
		return _err(ERR_INSUFFICIENT_FUNDS)

	# Create the job.
	var job: ConstructionJob = _make_job(building_id, slot_id, 1, queue_slot, bd)
	_register_job(job)
	EventBus.construction_enqueued.emit(String(building_id), 1, queue_slot)
	return {"ok": true, "err": ERR_OK, "job_id": job.job_id}


## Enqueue an upgrade for an existing building at `slot_id`. Same return shape.
func enqueue_upgrade(slot_id: StringName) -> Dictionary:
	if not GameState.buildings.has(String(slot_id)):
		return _err(ERR_SLOT_NOT_FOUND)

	var entry: Dictionary = GameState.buildings[String(slot_id)]
	var building_id: StringName = StringName(String(entry.get("building_id", "")))
	var current_level: int = int(entry.get("level", 0))

	# Block if there's already an in-flight job on this slot.
	for j in get_all_jobs():
		if _slot_for_job(j) == slot_id:
			return _err(ERR_SLOT_OCCUPIED)

	var bd: BuildingData = _load_building_data(String(building_id))
	if bd == null:
		return _err(ERR_UNKNOWN_BUILDING)
	if current_level >= bd.max_level:
		return _err(ERR_MAX_LEVEL)

	var target_level: int = current_level + 1

	# Hold-level prereq for THIS upgrade (per_level array if specified, else flat).
	var hold_level: int = get_hq_level()
	var required_hold: int = bd.get_required_hold_level_at(target_level)
	# HQ self-upgrade: requires_hold_level for HQ refers to itself; allow if
	# current_level meets required_hold-1 (since the player is leveling HQ itself).
	if String(building_id) != String(DEFAULT_HQ_BUILDING_ID):
		if hold_level < required_hold:
			return _err(ERR_HOLD_LEVEL)

	# Queue capacity.
	var queue_slot: int = _find_free_queue_slot()
	if queue_slot < 0:
		return _err(ERR_QUEUE_FULL)

	# Cost for the target level.
	var cost: Dictionary = _cost_for_level(bd, target_level)
	if not ResourceManager.try_spend(cost):
		return _err(ERR_INSUFFICIENT_FUNDS)

	var job: ConstructionJob = _make_job(building_id, slot_id, target_level, queue_slot, bd)
	_register_job(job)
	EventBus.construction_enqueued.emit(String(building_id), target_level, queue_slot)
	return {"ok": true, "err": ERR_OK, "job_id": job.job_id}


## Cancel an in-flight job by job_id. Returns:
##   {"ok": bool, "err": String, "refund": Dictionary}
## On success: 50% refund (capacity-clamped), slot freed, emits construction_cancelled.
func cancel_job(job_id: StringName) -> Dictionary:
	if not _jobs.has(job_id):
		return {"ok": false, "err": ERR_JOB_NOT_FOUND, "refund": {}}
	var job: ConstructionJob = _jobs[job_id] as ConstructionJob
	var bd: BuildingData = _load_building_data(String(job.building_id))
	var refund_summary: Dictionary = {}
	if bd != null:
		var cost: Dictionary = _cost_for_level(bd, job.target_level)
		var refund_result: Dictionary = ResourceManager.refund(cost, 0.5)
		refund_summary = refund_result.get("added", {})

	_unregister_job(job)
	EventBus.construction_cancelled.emit(String(job.building_id), job.queue_slot, refund_summary)
	return {"ok": true, "err": ERR_OK, "refund": refund_summary}


## Tick all active jobs by `delta` seconds (real-time-elapsed; pause is handled
## by `_process` short-circuit, so callers don't need to gate it).
## Public so tests can drive without _process.
func tick(delta: float) -> void:
	if delta <= 0.0 or _jobs.is_empty():
		return
	var to_complete: Array[ConstructionJob] = []
	for job_id in _jobs.keys():
		var job: ConstructionJob = _jobs[job_id] as ConstructionJob
		job.advance(delta)
		# Throttled progress signal: every advance for now (subscribers can throttle).
		EventBus.construction_progress.emit(
			String(job.building_id), job.queue_slot, job.progress(), job.remaining_sec(),
		)
		if job.is_complete():
			to_complete.append(job)
	for job in to_complete:
		_complete_job(job)


## Settle offline progress in one shot. Advances every job by `elapsed_sec`,
## completing them in queue-order. Returns Array of completed jobs (snapshots
## as Dicts so callers can render an "offline summary" UI).
##
## NOTE: Does NOT emit progress signals (offline = silent), but DOES emit
## construction_completed + building_constructed/upgraded so downstream systems
## (ProductionManager, ResourceManager) recompute state properly.
func settle_offline(elapsed_sec: float) -> Array:
	if elapsed_sec <= 0.0 or _jobs.is_empty():
		return []
	var completed: Array = []
	# Process in queue_slot order so completions chain deterministically.
	var ordered: Array = get_all_jobs()
	for job in ordered:
		# Sub-tick: advance up to elapsed_sec and complete if past duration.
		var remaining: float = job.remaining_sec()
		var advance_amount: float = minf(remaining, elapsed_sec)
		job.advance(advance_amount)
		if job.is_complete():
			completed.append(job.to_dict())
			_complete_job(job)
	return completed


# ─── Save / Load ─────────────────────────────────────────────────────────────

## Snapshot current jobs for save serialization.
func to_dict() -> Dictionary:
	var jobs_array: Array = []
	for slot in MAX_QUEUE_SLOTS:
		var job_id: String = _slot_to_job[slot]
		if job_id == "":
			continue
		var job: ConstructionJob = _jobs.get(StringName(job_id), null) as ConstructionJob
		if job != null:
			jobs_array.append(job.to_dict())
	return {
		"queue_capacity": _queue_capacity,
		"jobs": jobs_array,
	}


## Restore jobs from save. Replaces all current jobs.
func from_dict(data: Dictionary) -> void:
	# Clear existing.
	_jobs.clear()
	for i in MAX_QUEUE_SLOTS:
		_slot_to_job[i] = ""

	var jobs_array: Array = data.get("jobs", [])
	for jd in jobs_array:
		var job: ConstructionJob = ConstructionJob.from_dict(jd)
		_jobs[job.job_id] = job
		if job.queue_slot >= 0 and job.queue_slot < MAX_QUEUE_SLOTS:
			_slot_to_job[job.queue_slot] = String(job.job_id)
	# Recompute capacity from current HQ level (data may pre-date last upgrade).
	_recompute_queue_capacity()


## Reset for new game (called by SaveManager on new game start).
func reset_for_new_game() -> void:
	_jobs.clear()
	for i in MAX_QUEUE_SLOTS:
		_slot_to_job[i] = ""
	_ensure_hq_seeded()
	_recompute_queue_capacity()


# ─── Internal ────────────────────────────────────────────────────────────────

func _err(code: String) -> Dictionary:
	return {"ok": false, "err": code, "job_id": &""}


func _make_job(building_id: StringName, slot_id: StringName, target_level: int,
		queue_slot: int, bd: BuildingData) -> ConstructionJob:
	var job: ConstructionJob = ConstructionJob.new()
	job.job_id = ConstructionJob.generate_job_id()
	job.building_id = building_id
	job.queue_slot = queue_slot
	job.target_level = target_level
	job.start_unix = int(Time.get_unix_time_from_system())
	job.duration_sec = bd.get_build_time_at(target_level)
	job.elapsed_sec = 0.0
	job.paused_sec = 0.0
	# Cache slot_id on the job via metadata (RefCounted has no metadata API).
	# We use a parallel dict to map job_id -> slot_id.
	_job_slot_map[job.job_id] = slot_id
	return job


func _register_job(job: ConstructionJob) -> void:
	_jobs[job.job_id] = job
	if job.queue_slot >= 0 and job.queue_slot < MAX_QUEUE_SLOTS:
		_slot_to_job[job.queue_slot] = String(job.job_id)


func _unregister_job(job: ConstructionJob) -> void:
	_jobs.erase(job.job_id)
	if job.queue_slot >= 0 and job.queue_slot < MAX_QUEUE_SLOTS:
		if _slot_to_job[job.queue_slot] == String(job.job_id):
			_slot_to_job[job.queue_slot] = ""
	_job_slot_map.erase(job.job_id)


func _complete_job(job: ConstructionJob) -> void:
	# Apply effect to GameState.buildings.
	var slot_id: StringName = _slot_for_job(job)
	var slot_key: String = String(slot_id)
	var existing: Dictionary = GameState.buildings.get(slot_key, {})
	GameState.buildings[slot_key] = {
		"slot_id": slot_key,
		"building_id": String(job.building_id),
		"level": job.target_level,
		"stage": GameEnums.BuildingStage.NORMAL,
		"completed_unix": int(Time.get_unix_time_from_system()),
		"last_tick_unix": int(Time.get_unix_time_from_system()),
		"stored": existing.get("stored", 0),
	}
	GameState.stats["buildings_built"] = int(GameState.stats.get("buildings_built", 0)) + 1

	# Emit completion signals.
	EventBus.construction_completed.emit(String(job.building_id), job.queue_slot)
	if job.target_level == 1:
		EventBus.building_constructed.emit(String(job.building_id), Vector2i.ZERO)
	else:
		EventBus.building_upgraded.emit(String(job.building_id), job.target_level)

	# Free the slot.
	_unregister_job(job)


func _find_free_queue_slot() -> int:
	for i in _queue_capacity:
		if _slot_to_job[i] == "":
			return i
	return -1


func _recompute_queue_capacity() -> void:
	var hq_level: int = get_hq_level()
	var new_cap: int = int(HQ_LEVEL_TO_QUEUE_SLOTS.get(hq_level, 1))
	new_cap = clampi(new_cap, 1, MAX_QUEUE_SLOTS)
	if new_cap != _queue_capacity:
		var old_cap: int = _queue_capacity
		_queue_capacity = new_cap
		if new_cap > old_cap:
			EventBus.queue_slot_unlocked.emit(GameEnums.QueueType.CONSTRUCTION, new_cap)


func _on_building_upgraded(building_id: String, _new_stage: int) -> void:
	# HQ upgrades may unlock new queue slots.
	if building_id == String(DEFAULT_HQ_BUILDING_ID):
		_recompute_queue_capacity()


func _on_battle_paused() -> void:
	_pause_started_unix = int(Time.get_unix_time_from_system())


func _on_battle_resumed() -> void:
	if _pause_started_unix <= 0:
		return
	var paused_for: int = int(Time.get_unix_time_from_system()) - _pause_started_unix
	_pause_started_unix = 0
	for j in _jobs.values():
		(j as ConstructionJob).record_pause(float(paused_for))


func _ensure_hq_seeded() -> void:
	if GameState.buildings.has(String(HQ_SLOT_ID)):
		return
	GameState.buildings[String(HQ_SLOT_ID)] = {
		"slot_id": String(HQ_SLOT_ID),
		"building_id": String(DEFAULT_HQ_BUILDING_ID),
		"level": 1,
		"stage": GameEnums.BuildingStage.NORMAL,
		"completed_unix": int(Time.get_unix_time_from_system()),
		"last_tick_unix": int(Time.get_unix_time_from_system()),
		"stored": 0,
	}


func _slot_for_job(job: ConstructionJob) -> StringName:
	return _job_slot_map.get(job.job_id, &"")


# job_id -> slot_id sidecar (RefCounted has no metadata).
var _job_slot_map: Dictionary = {}

# Tracks when battle_paused fired so we can compute paused_sec on resume.
var _pause_started_unix: int = 0


func _cost_for_level(bd: BuildingData, level: int) -> Dictionary:
	return {
		"gold": bd.get_cost_gold_at(level),
		"wood": bd.get_cost_wood_at(level),
	}


## Load BuildingData by id from resources/buildings/{race}/{id}.tres.
## Same convention as ResourceManager._load_building_data.
func _load_building_data(building_id: String) -> BuildingData:
	var parts: PackedStringArray = building_id.rsplit("_", true, 1)
	if parts.size() < 2:
		return null
	var race: String = parts[1]
	var path: String = "res://resources/buildings/%s/%s.tres" % [race, building_id]
	if not ResourceLoader.exists(path):
		return null
	return load(path) as BuildingData
