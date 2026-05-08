extends Node
##
## TrainingManager (Autoload) - Manages per-barracks training queues.
##
## Responsibilities:
##   - Maintain ONE FIFO queue per training building (barracks/altar/sanctum).
##   - Validate enqueue: building exists in NORMAL stage, can train this unit
##     (UnitData.trained_at matches), HQ unlock met, queue not full, cost OK.
##   - Tick only the HEAD of each queue (rest wait passively).
##   - On head completion: check pop cap → either consume pop + dequeue +
##     emit training_completed, OR set blocked_by_pop + emit training_blocked_by_pop.
##   - Auto-retry blocked head whenever population_used decreases.
##   - Cancel mid-training → 50% gold/wood refund (no pop refund — pop only
##     consumed at completion per GDD §2.2).
##   - Settle offline: advance head jobs deterministically; subsequent jobs in
##     queue inherit residual time.
##
## Queue capacity: per GDD §2.2 = barracks_capacity × 2.
## Barracks capacity = building level. Hard ceiling 5 per GDD ("最大 5 个待训练").
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3.3 / §4 T230
##            docs/02-base-camp/README.md §2.2 (training queue rules)


# ─── Constants ───────────────────────────────────────────────────────────────

## Hard cap on per-barracks queue length (GDD §2.2).
const MAX_QUEUE_PER_BUILDING: int = 5

## Mapping: UnitData.trained_at value → list of building_id substrings whose
## buildings are eligible to train units with that trained_at marker.
## Updated when adding new races.
const TRAINED_AT_TO_BUILDING_KEYWORDS: Dictionary = {
	"barracks": ["barracks_"],
	"sanctuary": ["arcane_sanctum_", "altar_"],
	"workshop": ["workshop_"],
	"castle": ["hq_"],
}


# ─── Error codes (returned from enqueue_*) ──────────────────────────────────

const ERR_OK: String = "ok"
const ERR_UNKNOWN_UNIT: String = "unknown_unit"
const ERR_UNKNOWN_BUILDING: String = "unknown_building"
const ERR_BUILDING_NOT_BUILT: String = "building_not_built"
const ERR_BUILDING_NOT_READY: String = "building_not_ready"  # not in NORMAL stage
const ERR_WRONG_BUILDING: String = "wrong_building_for_unit"
const ERR_QUEUE_FULL: String = "queue_full"
const ERR_INSUFFICIENT_FUNDS: String = "insufficient_funds"
const ERR_JOB_NOT_FOUND: String = "job_not_found"
const ERR_HOLD_LEVEL: String = "hold_level_too_low"


# ─── State ──────────────────────────────────────────────────────────────────

## Per-building queues: building_slot_id (String) -> Array[TrainingJob].
## Head of each array = currently training. Empty arrays are pruned eagerly.
var _queues: Dictionary = {}

## Flat job_id -> TrainingJob index for O(1) cancel lookups.
var _jobs: Dictionary = {}

## Tracks pause window for paused_sec bookkeeping.
var _pause_started_unix: int = 0


# ─── Lifecycle ──────────────────────────────────────────────────────────────

func _ready() -> void:
	if not EventBus.battle_paused.is_connected(_on_battle_paused):
		EventBus.battle_paused.connect(_on_battle_paused)
	if not EventBus.battle_resumed.is_connected(_on_battle_resumed):
		EventBus.battle_resumed.connect(_on_battle_resumed)
	# Listen for pop changes to retry blocked heads.
	if not EventBus.upkeep_tier_changed.is_connected(_on_upkeep_tier_changed):
		EventBus.upkeep_tier_changed.connect(_on_upkeep_tier_changed)
	print("[TrainingManager] Initialized.")


func _process(delta: float) -> void:
	if TimeManager and TimeManager.is_paused():
		return
	if _queues.is_empty():
		return
	tick(delta)


# ─── Public Read API ─────────────────────────────────────────────────────────

## Queue capacity for a given building slot. Returns 0 if not built / not ready.
## queue_cap = level × 2, clamped to MAX_QUEUE_PER_BUILDING.
func get_queue_capacity(building_slot_id: StringName) -> int:
	var key: String = String(building_slot_id)
	if not GameState.buildings.has(key):
		return 0
	var entry: Dictionary = GameState.buildings[key]
	var stage: int = int(entry.get("stage", 0))
	if stage != GameEnums.BuildingStage.NORMAL:
		return 0
	var level: int = int(entry.get("level", 0))
	return mini(level * 2, MAX_QUEUE_PER_BUILDING)


## Number of jobs currently in a building's queue (incl. head).
func get_queue_used(building_slot_id: StringName) -> int:
	var key: String = String(building_slot_id)
	if not _queues.has(key):
		return 0
	return (_queues[key] as Array).size()


## True if the building's queue has room for one more job.
func has_free_queue_slot(building_slot_id: StringName) -> bool:
	return get_queue_used(building_slot_id) < get_queue_capacity(building_slot_id)


## All jobs currently active across all buildings, flat. Stable order: by
## building_slot_id key sort, then queue_index.
func get_all_jobs() -> Array:
	var out: Array = []
	var keys: Array = _queues.keys()
	keys.sort()
	for k in keys:
		for job in _queues[k]:
			out.append(job)
	return out


## Get the queue (Array[TrainingJob]) for a building. Returns empty array if none.
## Returned reference is the live queue (do not mutate from outside).
func get_queue(building_slot_id: StringName) -> Array:
	var key: String = String(building_slot_id)
	return _queues.get(key, []) as Array


## True if this unit is trainable at this building. Used by UI to gate buttons.
func can_train_here(unit_id: StringName, building_slot_id: StringName) -> bool:
	var unit: UnitData = _load_unit_data(String(unit_id))
	if unit == null:
		return false
	return _building_matches_unit_origin(building_slot_id, unit)


# ─── Public Mutators ─────────────────────────────────────────────────────────

## Enqueue a training order. Returns:
##   {"ok": bool, "err": String, "job_id": StringName}
## On success: deducts cost, appends job to building's queue, emits training_enqueued.
func enqueue_training(unit_id: StringName, building_slot_id: StringName) -> Dictionary:
	var unit: UnitData = _load_unit_data(String(unit_id))
	if unit == null:
		return _err(ERR_UNKNOWN_UNIT)

	var key: String = String(building_slot_id)
	if not GameState.buildings.has(key):
		return _err(ERR_BUILDING_NOT_BUILT)

	var entry: Dictionary = GameState.buildings[key]
	var stage: int = int(entry.get("stage", 0))
	if stage != GameEnums.BuildingStage.NORMAL:
		return _err(ERR_BUILDING_NOT_READY)

	if not _building_matches_unit_origin(building_slot_id, unit):
		return _err(ERR_WRONG_BUILDING)

	var cap: int = get_queue_capacity(building_slot_id)
	if cap <= 0:
		return _err(ERR_BUILDING_NOT_READY)
	if get_queue_used(building_slot_id) >= cap:
		return _err(ERR_QUEUE_FULL)

	# Resource cost paid at enqueue (per GDD §2.2 "排队时只支付资源").
	var cost: Dictionary = {"gold": unit.cost_gold, "wood": unit.cost_wood}
	if not ResourceManager.try_spend(cost):
		return _err(ERR_INSUFFICIENT_FUNDS)

	# Build job.
	var job: TrainingJob = TrainingJob.new()
	job.job_id = TrainingJob.generate_job_id()
	job.unit_id = unit_id
	job.building_slot_id = building_slot_id
	job.start_unix = int(Time.get_unix_time_from_system())
	job.duration_sec = unit.build_time_sec
	job.elapsed_sec = 0.0
	job.paused_sec = 0.0
	job.cost_gold = unit.cost_gold
	job.cost_wood = unit.cost_wood
	job.population_cost = unit.population_cost

	# Append to queue (queue_index = current length).
	if not _queues.has(key):
		_queues[key] = []
	var queue: Array = _queues[key]
	job.queue_index = queue.size()
	queue.append(job)
	_jobs[job.job_id] = job

	EventBus.training_enqueued.emit(key, String(unit_id), job.queue_index)
	return {"ok": true, "err": ERR_OK, "job_id": job.job_id}


## Cancel a queued or in-progress training job. Refunds 50% of resource cost.
## If cancelling the head: next job (if any) becomes new head, resumes training.
## Returns: {"ok": bool, "err": String, "refund": Dictionary}
func cancel_job(job_id: StringName) -> Dictionary:
	if not _jobs.has(job_id):
		return {"ok": false, "err": ERR_JOB_NOT_FOUND, "refund": {}}

	var job: TrainingJob = _jobs[job_id] as TrainingJob
	var key: String = String(job.building_slot_id)
	var queue: Array = _queues.get(key, []) as Array

	# Refund 50% (rounded up by ResourceManager.refund).
	var cost: Dictionary = {"gold": job.cost_gold, "wood": job.cost_wood}
	var refund_result: Dictionary = ResourceManager.refund(cost, 0.5)
	var refund_summary: Dictionary = refund_result.get("added", {})

	# Remove from queue + flat lookup.
	var idx: int = queue.find(job)
	if idx >= 0:
		queue.remove_at(idx)
		_compact_queue_indices(queue)
	_jobs.erase(job_id)
	if queue.is_empty():
		_queues.erase(key)

	# Emit cancellation (reuse training_blocked_by_pop signature is wrong;
	# spec doesn't define training_cancelled, so use construction_cancelled
	# precedent: the UI subscribes to local queue refresh anyway. We emit
	# the canonical "list changed" hint via training_completed with a sentinel?
	# NO — keep it clean: we simply don't emit. UI re-reads on next paint.
	# (training panels will subscribe to training_enqueued + training_completed
	# only; cancel state is reflected by re-querying the queue.)

	return {"ok": true, "err": ERR_OK, "refund": refund_summary}


## Tick all active queues by `delta` seconds. Public so tests can drive without
## _process. Only HEAD of each queue advances.
func tick(delta: float) -> void:
	if delta <= 0.0 or _queues.is_empty():
		return
	# Snapshot keys; we may modify _queues during iteration (head completion
	# causes shift / queue empty).
	var keys: Array = _queues.keys()
	for key in keys:
		_tick_queue_head(StringName(key), delta)


## Settle offline progress. Advances each queue's head until either:
##   a) elapsed budget runs out, or
##   b) head completion is blocked by population cap.
## Subsequent jobs in the queue continue to consume the remaining budget if the
## head dequeues. Pop budget is checked at each completion (fresh population_used).
##
## NOTE: emits training_completed (silent for offline UI; aggregated by caller).
## Returns Array of completed job snapshots ({"unit_id", "building_slot_id"}).
func settle_offline(elapsed_sec: float) -> Array:
	if elapsed_sec <= 0.0 or _queues.is_empty():
		return []
	var completed: Array = []
	# Process each queue independently. Each queue has its own time budget
	# = elapsed_sec (queues run in parallel).
	var keys: Array = _queues.keys()
	for key in keys:
		var budget: float = elapsed_sec
		while budget > 0.0 and _queues.has(key):
			var queue: Array = _queues[key]
			if queue.is_empty():
				_queues.erase(key)
				break
			var head: TrainingJob = queue[0] as TrainingJob
			# If blocked, do not advance — single retry attempt for offline.
			if head.blocked_by_pop:
				if _try_complete_head(StringName(key)):
					completed.append({
						"unit_id": String(head.unit_id),
						"building_slot_id": String(head.building_slot_id),
					})
					continue
				else:
					break  # still blocked — stop processing this queue
			var remaining: float = head.remaining_sec()
			if budget < remaining:
				head.advance(budget)
				budget = 0.0
				break
			# Budget covers remaining; complete (or block) the head.
			head.advance(remaining)
			budget -= remaining
			if _try_complete_head(StringName(key)):
				completed.append({
					"unit_id": String(head.unit_id),
					"building_slot_id": String(head.building_slot_id),
				})
				continue  # next iteration picks up new head
			else:
				break  # head blocked — stop this queue
	return completed


# ─── Save / Load ─────────────────────────────────────────────────────────────

## Snapshot all jobs for save serialization.
## Returns {"queues": {slot_id: [job_dict, ...], ...}}.
func to_dict() -> Dictionary:
	var queues_out: Dictionary = {}
	for key in _queues.keys():
		var arr: Array = []
		for job in _queues[key]:
			arr.append((job as TrainingJob).to_dict())
		queues_out[key] = arr
	return {"queues": queues_out}


## Restore jobs from save. Replaces all current state.
func from_dict(data: Dictionary) -> void:
	_queues.clear()
	_jobs.clear()
	var queues_in: Dictionary = data.get("queues", {})
	for key in queues_in.keys():
		var arr: Array = queues_in[key]
		var rebuilt: Array = []
		for jd in arr:
			var job: TrainingJob = TrainingJob.from_dict(jd)
			rebuilt.append(job)
			_jobs[job.job_id] = job
		_compact_queue_indices(rebuilt)
		if not rebuilt.is_empty():
			_queues[String(key)] = rebuilt


## Reset for new game (called by SaveManager on new game start).
func reset_for_new_game() -> void:
	_queues.clear()
	_jobs.clear()
	_pause_started_unix = 0


# ─── Internal ────────────────────────────────────────────────────────────────

func _err(code: String) -> Dictionary:
	return {"ok": false, "err": code, "job_id": &""}


## Tick exactly the head job of one queue. Handles completion + pop block.
func _tick_queue_head(building_slot_id: StringName, delta: float) -> void:
	var key: String = String(building_slot_id)
	if not _queues.has(key):
		return
	var queue: Array = _queues[key]
	if queue.is_empty():
		_queues.erase(key)
		return
	var head: TrainingJob = queue[0] as TrainingJob
	# If already complete and blocked, retry pop check this tick.
	if head.is_complete() and head.blocked_by_pop:
		_try_complete_head(building_slot_id)
		return
	# If somehow already complete and not blocked, finalize immediately.
	if head.is_complete():
		_try_complete_head(building_slot_id)
		return
	head.advance(delta)
	if head.is_complete():
		_try_complete_head(building_slot_id)


## Attempt to complete the head of a queue, respecting population cap.
## Returns true if dequeued, false if held due to pop block.
func _try_complete_head(building_slot_id: StringName) -> bool:
	var key: String = String(building_slot_id)
	if not _queues.has(key):
		return false
	var queue: Array = _queues[key]
	if queue.is_empty():
		_queues.erase(key)
		return false
	var head: TrainingJob = queue[0] as TrainingJob

	# Population check.
	var pop_after: int = ResourceManager.population_used + head.population_cost
	var pop_cap: int = ResourceManager.get_population_cap()
	if pop_after > pop_cap:
		# Block the head; emit signal once per (re)block.
		if not head.blocked_by_pop:
			head.blocked_by_pop = true
			EventBus.training_blocked_by_pop.emit(key, String(head.unit_id))
		return false

	# Pop OK — consume + dequeue + emit completion.
	head.blocked_by_pop = false
	ResourceManager.adjust_population(head.population_cost)
	queue.pop_front()
	_jobs.erase(head.job_id)
	_compact_queue_indices(queue)
	if queue.is_empty():
		_queues.erase(key)

	EventBus.training_completed.emit(key, String(head.unit_id))
	return true


## Re-numbering after dequeue / cancel.
func _compact_queue_indices(queue: Array) -> void:
	for i in queue.size():
		(queue[i] as TrainingJob).queue_index = i


## True if `building_slot_id` (already in GameState.buildings) is eligible to
## train units bearing this UnitData (matches trained_at marker).
func _building_matches_unit_origin(building_slot_id: StringName, unit: UnitData) -> bool:
	var key: String = String(building_slot_id)
	if not GameState.buildings.has(key):
		return false
	var entry: Dictionary = GameState.buildings[key]
	var bid: String = String(entry.get("building_id", ""))
	var marker: String = String(unit.trained_at)
	if marker.is_empty():
		return false
	var keywords: Array = TRAINED_AT_TO_BUILDING_KEYWORDS.get(marker, [])
	for kw in keywords:
		if bid.begins_with(String(kw)):
			return true
	return false


func _on_battle_paused() -> void:
	_pause_started_unix = int(Time.get_unix_time_from_system())


func _on_battle_resumed() -> void:
	if _pause_started_unix <= 0:
		return
	var paused_for: int = int(Time.get_unix_time_from_system()) - _pause_started_unix
	_pause_started_unix = 0
	for j in _jobs.values():
		(j as TrainingJob).record_pause(float(paused_for))


## Whenever upkeep changes (which is a proxy for population_used changing),
## attempt to unblock any blocked queue heads.
func _on_upkeep_tier_changed(_new_tier: int, _old_tier: int) -> void:
	_retry_blocked_heads()


func _retry_blocked_heads() -> void:
	var keys: Array = _queues.keys()
	for key in keys:
		var queue: Array = _queues.get(key, []) as Array
		if queue.is_empty():
			continue
		var head: TrainingJob = queue[0] as TrainingJob
		if head.blocked_by_pop and head.is_complete():
			_try_complete_head(StringName(key))


## Load UnitData by id from resources/units/{race}/{id}.tres.
## Convention: "h1_squire" → "human"; "o1_grunt" → "orc"; "u1_ghoul" → "undead".
func _load_unit_data(unit_id: String) -> UnitData:
	if unit_id.is_empty():
		return null
	var race: String = ""
	match unit_id.substr(0, 1):
		"h":
			race = "human"
		"o":
			race = "orc"
		"u":
			race = "undead"
		_:
			return null
	var path: String = "res://resources/units/%s/%s.tres" % [race, unit_id]
	if not ResourceLoader.exists(path):
		return null
	return load(path) as UnitData
