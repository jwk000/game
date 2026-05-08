extends Node
##
## TechManager (Autoload) - Manages tech research queue + researched-tech state.
##
## Responsibilities:
##   - Maintain a single research queue (1 active job; queue capacity = 1 in M2,
##     can grow in M4 with parallel research). Per GDD §2.2: research lab has its
##     own queue, NOT shared with construction.
##   - Validate enqueue: tech exists, prerequisites researched, hold_level high
##     enough, research lab built + at sufficient level, not already researched
##     at max_level, cost OK.
##   - Tick the active job each frame (only ONE job runs).
##   - On completion: mark tech researched at `level`, apply effects, emit
##     `tech_researched` + (if applicable) `unit_unlocked`.
##   - Cancel mid-research → 50% gold/wood refund.
##   - Settle offline: advance active job by elapsed_sec; complete iff covered.
##   - Persistence: save researched_techs map + active_research snapshot.
##
## Effect application:
##   - Effects are stored in TechData.effects_per_level (Array[Dictionary]).
##   - In M2 we record applied effects in `_applied_modifiers` (id -> level).
##     Battle/UI consumers read these via `get_active_modifiers()`.
##   - Special "unlock" effects ({"type": "unlock_unit", "unit_id": "..."})
##     populate `_unlocked_units` and emit `unit_unlocked`.
##
## Reference: docs/02-base-camp/dev-plan-m2.md §4 T250
##            docs/04-tech-tree/README.md §4.3 (human T1 tree)


# ─── Constants ───────────────────────────────────────────────────────────────

## Building keyword that maps to "research_lab" researched_at marker.
const RESEARCH_LAB_KEYWORD: String = "research_lab_"

## Maximum simultaneous research jobs (M2 = 1; M4 may raise).
const MAX_ACTIVE_RESEARCH: int = 1

## Refund ratio when cancelling in-progress research.
const CANCEL_REFUND_RATIO: float = 0.5


# ─── Error codes (returned from enqueue_research) ───────────────────────────

const ERR_OK: String = "ok"
const ERR_UNKNOWN_TECH: String = "unknown_tech"
const ERR_ALREADY_MAX_LEVEL: String = "already_max_level"
const ERR_PREREQ_NOT_MET: String = "prerequisite_not_met"
const ERR_HOLD_LEVEL: String = "hold_level_too_low"
const ERR_LAB_NOT_BUILT: String = "research_lab_not_built"
const ERR_LAB_LEVEL: String = "research_lab_level_too_low"
const ERR_QUEUE_FULL: String = "research_queue_full"
const ERR_INSUFFICIENT_FUNDS: String = "insufficient_funds"
const ERR_ALREADY_RESEARCHING: String = "already_researching_this_tech"
const ERR_NOT_RESEARCHING: String = "no_active_research"


# ─── State ──────────────────────────────────────────────────────────────────

## Map of tech_id (String) → highest researched level (int). 1-based.
##   "t1_iron_weapons" -> 1   means level 1 researched.
var _researched_techs: Dictionary = {}

## Set of unit_ids unlocked by tech research. Stored as Dictionary{unit_id:true}
## for O(1) lookup.
var _unlocked_units: Dictionary = {}

## Currently active research job, or null if none. Dictionary shape:
##   {
##     "tech_id": String,
##     "level": int,            # the level being researched (1..max_level)
##     "start_unix": int,
##     "duration_sec": float,
##     "elapsed_sec": float,
##     "paused_sec": float,
##     "cost_gold": int,
##     "cost_wood": int,
##   }
var _active_research: Dictionary = {}

## Tracks pause window for paused_sec bookkeeping.
var _pause_started_unix: int = 0


# ─── Lifecycle ──────────────────────────────────────────────────────────────

func _ready() -> void:
	if not EventBus.battle_paused.is_connected(_on_battle_paused):
		EventBus.battle_paused.connect(_on_battle_paused)
	if not EventBus.battle_resumed.is_connected(_on_battle_resumed):
		EventBus.battle_resumed.connect(_on_battle_resumed)
	print("[TechManager] Initialized.")


func _process(delta: float) -> void:
	if TimeManager and TimeManager.is_paused():
		return
	if _active_research.is_empty():
		return
	tick(delta)


# ─── Public Read API ─────────────────────────────────────────────────────────

## Highest researched level for a tech, or 0 if not researched.
func get_researched_level(tech_id: StringName) -> int:
	return int(_researched_techs.get(String(tech_id), 0))


## True iff the tech has been researched at least once (any level >= 1).
func is_researched(tech_id: StringName) -> bool:
	return get_researched_level(tech_id) >= 1


## True iff the unit has been unlocked by tech research.
## (For T1 priest_training / arcane_studies in M2.)
func is_unit_unlocked(unit_id: StringName) -> bool:
	return _unlocked_units.has(String(unit_id))


## Returns the currently active research as a snapshot Dictionary, or {} if none.
func get_active_research() -> Dictionary:
	return _active_research.duplicate(true)


## Returns the count of active research jobs (0 or 1 in M2).
func get_active_count() -> int:
	return 0 if _active_research.is_empty() else 1


## Returns research queue capacity. M2 = 1; honors MAX_ACTIVE_RESEARCH.
## Returns 0 if research lab not built / not in NORMAL stage.
func get_queue_capacity() -> int:
	if _find_research_lab_slot().is_empty():
		return 0
	return MAX_ACTIVE_RESEARCH


## True iff a research order can be enqueued right now (lab built + slot free).
func has_free_queue_slot() -> bool:
	return get_active_count() < get_queue_capacity()


## Aggregated active modifiers from all researched techs.
## Returns Dictionary keyed by `target` group:
##   {
##     "<target_key>": [{"type":..., "value":..., "tech_id":..., "level":...}, ...],
##     ...
##   }
## Battle systems can iterate by target_key and apply effects.
##
## Note: M4 will replace this with a typed modifier system; for M2 we just
## return the raw effects with tech_id/level annotated.
func get_active_modifiers() -> Dictionary:
	var out: Dictionary = {}
	for tech_id in _researched_techs.keys():
		var level: int = int(_researched_techs[tech_id])
		var data: TechData = _load_tech_data(String(tech_id))
		if data == null:
			continue
		for lv in range(1, level + 1):
			var eff: Dictionary = data.get_effects_at(lv)
			if eff.is_empty():
				continue
			var target_key: String = String(eff.get("target", ""))
			if not out.has(target_key):
				out[target_key] = []
			var enriched: Dictionary = eff.duplicate(true)
			enriched["tech_id"] = tech_id
			enriched["level"] = lv
			(out[target_key] as Array).append(enriched)
	return out


## Convenience: list all unlocked unit_ids (sorted).
func get_unlocked_units() -> Array:
	var arr: Array = _unlocked_units.keys()
	arr.sort()
	return arr


# ─── Public Mutators ─────────────────────────────────────────────────────────

## Enqueue research for a tech. In M2 only ONE research can run at a time.
##
## Returns:
##   {"ok": bool, "err": String, "tech_id": String, "level": int}
##
## On success: deducts cost, sets _active_research, emits research_enqueued
## and tech_research_started.
func enqueue_research(tech_id: StringName) -> Dictionary:
	var tech: TechData = _load_tech_data(String(tech_id))
	if tech == null:
		return _err(ERR_UNKNOWN_TECH, tech_id)

	# Already researching THIS tech?
	if not _active_research.is_empty() and String(_active_research.get("tech_id", "")) == String(tech_id):
		return _err(ERR_ALREADY_RESEARCHING, tech_id)

	# Capacity (= lab built + free slot).
	var lab_slot: String = _find_research_lab_slot()
	if lab_slot.is_empty():
		return _err(ERR_LAB_NOT_BUILT, tech_id)
	if not has_free_queue_slot():
		return _err(ERR_QUEUE_FULL, tech_id)

	# Lab level vs. tech tier (T1 → lab Lv1, T2 → lab Lv2, T3 → lab Lv3).
	var lab_level: int = _get_lab_level(lab_slot)
	var required_lab_level: int = _tech_tier_required_lab_level(tech)
	if lab_level < required_lab_level:
		return _err(ERR_LAB_LEVEL, tech_id)

	# Hold level requirement.
	var hold_level: int = _get_hold_level()
	if hold_level < tech.requires_hold_level:
		return _err(ERR_HOLD_LEVEL, tech_id)

	# Already at max level?
	var current_level: int = get_researched_level(tech_id)
	if current_level >= tech.max_level:
		return _err(ERR_ALREADY_MAX_LEVEL, tech_id)
	var next_level: int = current_level + 1

	# Prerequisites at level >= 1.
	for prereq in tech.prerequisite_techs:
		if prereq == null:
			continue
		var prereq_data: TechData = prereq as TechData
		if prereq_data == null:
			continue
		if get_researched_level(prereq_data.tech_id) < 1:
			return _err(ERR_PREREQ_NOT_MET, tech_id)

	# Cost.
	var cost_gold: int = tech.get_cost_gold_at(next_level)
	var cost_wood: int = tech.get_cost_wood_at(next_level)
	var cost: Dictionary = {"gold": cost_gold, "wood": cost_wood}
	if not ResourceManager.try_spend(cost):
		return _err(ERR_INSUFFICIENT_FUNDS, tech_id)

	# Create active job.
	_active_research = {
		"tech_id": String(tech_id),
		"level": next_level,
		"start_unix": int(Time.get_unix_time_from_system()),
		"duration_sec": tech.get_research_time_at(next_level),
		"elapsed_sec": 0.0,
		"paused_sec": 0.0,
		"cost_gold": cost_gold,
		"cost_wood": cost_wood,
	}

	EventBus.research_enqueued.emit(String(tech_id))
	EventBus.tech_research_started.emit(String(tech_id))
	return {"ok": true, "err": ERR_OK, "tech_id": String(tech_id), "level": next_level}


## Cancel the active research job. Refunds 50% of paid resources.
## Returns: {"ok": bool, "err": String, "refund": Dictionary}
func cancel_active_research() -> Dictionary:
	if _active_research.is_empty():
		return {"ok": false, "err": ERR_NOT_RESEARCHING, "refund": {}}
	var tech_id: String = String(_active_research.get("tech_id", ""))
	var cost: Dictionary = {
		"gold": int(_active_research.get("cost_gold", 0)),
		"wood": int(_active_research.get("cost_wood", 0)),
	}
	var refund_result: Dictionary = ResourceManager.refund(cost, CANCEL_REFUND_RATIO)
	var refund_summary: Dictionary = refund_result.get("added", {})
	_active_research.clear()
	EventBus.tech_research_cancelled.emit(tech_id, refund_summary)
	return {"ok": true, "err": ERR_OK, "refund": refund_summary}


## Tick the active research by `delta` seconds. Public so tests can drive
## without _process. No-op if no active research.
func tick(delta: float) -> void:
	if delta <= 0.0 or _active_research.is_empty():
		return
	var elapsed: float = float(_active_research.get("elapsed_sec", 0.0)) + delta
	_active_research["elapsed_sec"] = elapsed
	var duration: float = float(_active_research.get("duration_sec", 0.0))
	if elapsed >= duration:
		_complete_active_research()


## Settle offline progress for the active research only.
## Returns Array of completed tech snapshots: [{"tech_id", "level"}, ...].
## (M2: at most one entry, since queue capacity = 1.)
func settle_offline(elapsed_sec: float) -> Array:
	if elapsed_sec <= 0.0 or _active_research.is_empty():
		return []
	var completed: Array = []
	var remaining: float = max(0.0, float(_active_research.get("duration_sec", 0.0))
		- float(_active_research.get("elapsed_sec", 0.0)))
	if elapsed_sec < remaining:
		_active_research["elapsed_sec"] = float(_active_research.get("elapsed_sec", 0.0)) + elapsed_sec
		return completed
	# Covers full remaining: complete the job.
	_active_research["elapsed_sec"] = float(_active_research.get("duration_sec", 0.0))
	var snapshot: Dictionary = {
		"tech_id": String(_active_research.get("tech_id", "")),
		"level": int(_active_research.get("level", 1)),
	}
	_complete_active_research()
	completed.append(snapshot)
	# Note: M2 has only 1 active research, so excess budget (elapsed_sec - remaining)
	# is discarded. M4 will dequeue next research and consume the budget.
	return completed


## Apply tech effects directly (test hook; normally called by _complete_active_research).
## Sets _researched_techs[tech_id] = level, processes unlock effects, emits unit_unlocked.
## Idempotent for same level.
func apply_tech_effect(tech_id: StringName, level: int = 1) -> void:
	var tech: TechData = _load_tech_data(String(tech_id))
	if tech == null:
		return
	var clamped_level: int = clampi(level, 1, tech.max_level)
	var current_level: int = get_researched_level(tech_id)
	if clamped_level <= current_level:
		return  # already at/above this level
	_researched_techs[String(tech_id)] = clamped_level
	# Process unlock-type effects across [current_level+1 .. clamped_level].
	for lv in range(current_level + 1, clamped_level + 1):
		var eff: Dictionary = tech.get_effects_at(lv)
		_process_unlock_effect(eff)


# ─── Save / Load ─────────────────────────────────────────────────────────────

## Snapshot for save serialization.
func to_dict() -> Dictionary:
	return {
		"researched_techs": _researched_techs.duplicate(true),
		"unlocked_units": _unlocked_units.duplicate(true),
		"active_research": _active_research.duplicate(true),
	}


## Restore from save. Replaces all current state.
func from_dict(data: Dictionary) -> void:
	_researched_techs = (data.get("researched_techs", {}) as Dictionary).duplicate(true)
	_unlocked_units = (data.get("unlocked_units", {}) as Dictionary).duplicate(true)
	_active_research = (data.get("active_research", {}) as Dictionary).duplicate(true)


## Reset for new game.
func reset_for_new_game() -> void:
	_researched_techs.clear()
	_unlocked_units.clear()
	_active_research.clear()
	_pause_started_unix = 0


# ─── Internal ────────────────────────────────────────────────────────────────

func _err(code: String, tech_id: Variant = "") -> Dictionary:
	return {"ok": false, "err": code, "tech_id": String(tech_id), "level": 0}


## Complete the active research: apply effects, emit signals, clear active.
func _complete_active_research() -> void:
	if _active_research.is_empty():
		return
	var tech_id: String = String(_active_research.get("tech_id", ""))
	var level: int = int(_active_research.get("level", 1))
	_active_research.clear()
	apply_tech_effect(StringName(tech_id), level)
	EventBus.tech_researched.emit(tech_id)


## Process an unlock-type effect dict. Format:
##   {"type": "unlock_unit", "unit_id": "h3_field_priest"}
## Other effect types are stored passively in _researched_techs and read via
## get_active_modifiers() — not applied here.
func _process_unlock_effect(effect: Dictionary) -> void:
	if effect.is_empty():
		return
	var t: String = String(effect.get("type", ""))
	if t == "unlock_unit":
		var unit_id: String = String(effect.get("unit_id", ""))
		if unit_id.is_empty():
			return
		if _unlocked_units.has(unit_id):
			return
		_unlocked_units[unit_id] = true
		EventBus.unit_unlocked.emit(unit_id)


## Load TechData by id. Convention: resources/tech/{race}/{tech_id}.tres.
## Race is inferred by tech_id prefix:
##   "t1_iron_weapons" → tries human first, then orc, then undead.
##   Prefix doesn't encode race; we search 3 race folders.
func _load_tech_data(tech_id: String) -> TechData:
	if tech_id.is_empty():
		return null
	for race in ["human", "orc", "undead"]:
		var path: String = "res://resources/tech/%s/%s.tres" % [race, tech_id]
		if ResourceLoader.exists(path):
			return load(path) as TechData
	return null


## Find the slot_id of the (singleton) Research Lab in GameState.buildings.
## Returns "" if no lab is built and in NORMAL stage.
func _find_research_lab_slot() -> String:
	for key in GameState.buildings.keys():
		var entry: Dictionary = GameState.buildings[key]
		var bid: String = String(entry.get("building_id", ""))
		if not bid.begins_with(RESEARCH_LAB_KEYWORD):
			continue
		var stage: int = int(entry.get("stage", 0))
		if stage == GameEnums.BuildingStage.NORMAL:
			return String(key)
	return ""


## Read research lab's level from its GameState.buildings entry, or 0 if not built.
func _get_lab_level(slot_id: String) -> int:
	if slot_id.is_empty():
		return 0
	var entry: Dictionary = GameState.buildings.get(slot_id, {})
	return int(entry.get("level", 0))


## Read HQ (城堡) level from GameState.buildings, or 1 if HQ entry missing.
## Convention: HQ slot key is "hq" (1 per base camp).
func _get_hold_level() -> int:
	var entry: Dictionary = GameState.buildings.get("hq", {})
	if entry.is_empty():
		return 1
	return maxi(int(entry.get("level", 1)), 1)


## Map TechData → required lab level (1=T1, 2=T2, 3=T3).
## We infer tier from tech_id prefix: t1_/t2_/t3_. Default = 1.
func _tech_tier_required_lab_level(tech: TechData) -> int:
	var tid: String = String(tech.tech_id)
	if tid.begins_with("t2_"):
		return 2
	if tid.begins_with("t3_"):
		return 3
	return 1


func _on_battle_paused() -> void:
	_pause_started_unix = int(Time.get_unix_time_from_system())


func _on_battle_resumed() -> void:
	if _pause_started_unix <= 0:
		return
	var paused_for: int = int(Time.get_unix_time_from_system()) - _pause_started_unix
	_pause_started_unix = 0
	if not _active_research.is_empty():
		_active_research["paused_sec"] = float(_active_research.get("paused_sec", 0.0)) + float(paused_for)
