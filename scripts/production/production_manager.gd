extends Node
##
## ProductionManager - Autoload singleton for resource production (T230a).
##
## Responsibilities:
##   - Per-tick gold/wood accrual from built goldmines/lumbermills
##   - Applies upkeep multiplier to GOLD only (per WC3 / GDD §2.3)
##   - Routes all grants through ResourceManager.grant_capped (capacity-aware)
##   - Offline catch-up via settle_offline(elapsed_sec) — single one-shot grant
##   - Recomputes effective rates when buildings change (constructed / upgraded)
##   - Tick gated on TimeManager.is_paused()
##
## NOT in scope (deferred):
##   - Training queue (T230b/T240 — separate manager pass)
##   - Food/Mana production (no buildings produce these in M2)
##   - Wood upkeep multiplier (only gold is taxed by upkeep per WC3 rules)
##   - Diamond accrual (M5 monetization)
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3.3 / §4 T230
##            docs/02-base-camp/README.md §2.3 (Goldmine/Lumbermill tables)


# ─── Constants ──────────────────────────────────────────────────────────────

## Cap on offline accrual elapsed time (seconds). 8 hours per GDD.
const OFFLINE_CAP_SEC: int = 28800

## Production tick is per second; we drain fractional buffers when they reach 1.
const SECONDS_PER_MINUTE: float = 60.0


# ─── Runtime state ──────────────────────────────────────────────────────────

## Fractional accumulators — convert per-minute rates to integer grants over time.
var _gold_buffer: float = 0.0
var _wood_buffer: float = 0.0

## Cached base (pre-upkeep) rates — recomputed when buildings change.
var _base_gold_per_min: float = 0.0
var _base_wood_per_min: float = 0.0

## Last tick timestamp used to detect missed time when re-enabling.
var _last_tick_unix: int = 0


func _ready() -> void:
	# Recompute rates when buildings are built/upgraded.
	EventBus.building_constructed.connect(_on_buildings_changed)
	EventBus.building_upgraded.connect(_on_buildings_changed)
	EventBus.upkeep_tier_changed.connect(_on_upkeep_tier_changed)
	# Compute initial rates from current GameState (post-bootstrap HQ Lv1).
	_recompute_rates()
	_last_tick_unix = Time.get_unix_time_from_system()
	print("[ProductionManager] Initialized. base gold/min=%.2f wood/min=%.2f" % [
		_base_gold_per_min, _base_wood_per_min,
	])


func _process(delta: float) -> void:
	if TimeManager.is_paused():
		return
	tick(delta)


# ─── Public API ─────────────────────────────────────────────────────────────

## Per-frame production tick. delta in seconds.
## Drains gold/wood buffers when they cross integer thresholds; routes through
## ResourceManager.grant_capped so storage cap is respected.
func tick(delta: float) -> void:
	if delta <= 0.0:
		return

	var gold_rate: float = get_effective_gold_per_minute()
	var wood_rate: float = get_effective_wood_per_minute()

	_gold_buffer += gold_rate * delta / SECONDS_PER_MINUTE
	_wood_buffer += wood_rate * delta / SECONDS_PER_MINUTE

	var grant: Dictionary = {}
	if _gold_buffer >= 1.0:
		var gold_int: int = int(floor(_gold_buffer))
		grant["gold"] = gold_int
		_gold_buffer -= gold_int
	if _wood_buffer >= 1.0:
		var wood_int: int = int(floor(_wood_buffer))
		grant["wood"] = wood_int
		_wood_buffer -= wood_int

	if not grant.is_empty():
		ResourceManager.grant_capped(grant)


## One-shot offline catch-up. Called by SaveManager on load.
## Returns {"added": Dict, "capped_keys": Array, "elapsed_sec": int (clamped)}.
## elapsed_sec is clamped to OFFLINE_CAP_SEC.
func settle_offline(elapsed_sec: int) -> Dictionary:
	if elapsed_sec <= 0:
		return {"added": {}, "capped_keys": [], "elapsed_sec": 0}

	var clamped: int = mini(elapsed_sec, OFFLINE_CAP_SEC)
	var minutes: float = float(clamped) / SECONDS_PER_MINUTE

	var gold_rate: float = get_effective_gold_per_minute()
	var wood_rate: float = get_effective_wood_per_minute()

	var grant: Dictionary = {}
	var gold_amount: int = int(floor(gold_rate * minutes))
	var wood_amount: int = int(floor(wood_rate * minutes))
	if gold_amount > 0:
		grant["gold"] = gold_amount
	if wood_amount > 0:
		grant["wood"] = wood_amount

	if grant.is_empty():
		return {"added": {}, "capped_keys": [], "elapsed_sec": clamped}

	var result: Dictionary = ResourceManager.grant_capped(grant)
	result["elapsed_sec"] = clamped
	return result


## Effective (post-upkeep) gold rate per minute.
func get_effective_gold_per_minute() -> float:
	return _base_gold_per_min * ResourceManager.get_gold_upkeep_multiplier()


## Effective wood rate per minute (no upkeep multiplier — wood is untaxed).
func get_effective_wood_per_minute() -> float:
	return _base_wood_per_min


## Base (pre-upkeep) gold rate. Useful for HUD tooltips ("base / current").
func get_base_gold_per_minute() -> float:
	return _base_gold_per_min


func get_base_wood_per_minute() -> float:
	return _base_wood_per_min


## Reset state for a brand-new game. Called by GameState.reset_for_new_game.
func reset_for_new_game() -> void:
	_gold_buffer = 0.0
	_wood_buffer = 0.0
	_base_gold_per_min = 0.0
	_base_wood_per_min = 0.0
	_last_tick_unix = Time.get_unix_time_from_system()
	_recompute_rates()


## Save/load support.
func to_dict() -> Dictionary:
	return {
		"gold_buffer": _gold_buffer,
		"wood_buffer": _wood_buffer,
		"last_tick_unix": _last_tick_unix,
	}


func from_dict(data: Dictionary) -> void:
	_gold_buffer = float(data.get("gold_buffer", 0.0))
	_wood_buffer = float(data.get("wood_buffer", 0.0))
	_last_tick_unix = int(data.get("last_tick_unix", Time.get_unix_time_from_system()))
	_recompute_rates()


# ─── Internal ───────────────────────────────────────────────────────────────

## Walk GameState.buildings and sum gold/wood per-minute rates from all
## NORMAL-stage buildings using their current level.
func _recompute_rates() -> void:
	var gold_total: float = 0.0
	var wood_total: float = 0.0

	for slot_id in GameState.buildings.keys():
		var entry: Dictionary = GameState.buildings[slot_id]
		var stage: int = int(entry.get("stage", 0))
		# Only count fully-built buildings, NOT under-construction.
		if stage != GameEnums.BuildingStage.NORMAL:
			continue
		var building_id: String = String(entry.get("building_id", ""))
		if building_id == "":
			continue
		var bd: BuildingData = _load_building_data(building_id)
		if bd == null:
			continue
		var level: int = int(entry.get("level", 1))
		gold_total += bd.get_gold_per_minute_at(level)
		wood_total += bd.get_wood_per_minute_at(level)

	_base_gold_per_min = gold_total
	_base_wood_per_min = wood_total


func _on_buildings_changed(_building_id: String, _arg) -> void:
	_recompute_rates()


func _on_upkeep_tier_changed(_new_tier: int, _old_tier: int) -> void:
	# No rate changes needed — multiplier is computed on-demand via
	# ResourceManager.get_gold_upkeep_multiplier(). But if we wanted to flush
	# the gold buffer at the tier boundary we'd do it here. For M2 we let it
	# float (acceptable for a 1-minute granularity).
	pass


## Same loader convention as ResourceManager / BuildingManager.
func _load_building_data(building_id: String) -> BuildingData:
	var parts: PackedStringArray = building_id.rsplit("_", true, 1)
	if parts.size() < 2:
		return null
	var race: String = parts[1]
	var path: String = "res://resources/buildings/%s/%s.tres" % [race, building_id]
	if not ResourceLoader.exists(path):
		return null
	return load(path) as BuildingData
