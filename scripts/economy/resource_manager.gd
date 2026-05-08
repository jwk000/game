extends Node
##
## ResourceManager - Autoload singleton for resource economy (T210).
##
## Responsibilities:
##   - Wraps GameState.resources with capacity-aware mutations
##   - Tracks population (used / cap) and emits upkeep_tier_changed
##   - Computes food upkeep tier per WC3 rules (50/80 thresholds → -25%/-50% gold)
##   - Provides storage capacity lookup based on built Goldmine/Lumbermill levels
##   - Exposes try_spend / grant / set_value primitives that ProductionManager,
##     BuildingManager, TechManager all call (single mutation point)
##
## Reference: docs/02-base-camp/dev-plan-m2.md §3 (D5 food pressure),
##            docs/02-base-camp/README.md §2.3 (Goldmine/Lumbermill tables).
##
## NOT in scope (deferred):
##   - Diamond resource accrual (M5 monetization)
##   - Warehouse loot protection (v1.5 PvP)
##   - Production tick (T230 ProductionManager handles tick; this module is mutations only)


# ─── Constants ──────────────────────────────────────────────────────────────

## Hard cap on total population in the base camp (per WC3, GDD §2.3).
const POPULATION_HARD_CAP: int = 100

## Upkeep tier thresholds (population used). Above LOW_THRESHOLD → -25% gold.
## Above HIGH_THRESHOLD → -50% gold.
const UPKEEP_LOW_THRESHOLD: int = 50
const UPKEEP_HIGH_THRESHOLD: int = 80

## Multipliers applied to gold income per upkeep tier.
const UPKEEP_GOLD_MULTIPLIERS: Dictionary = {
	GameEnums.UpkeepTier.NONE: 1.00,
	GameEnums.UpkeepTier.LOW: 0.75,
	GameEnums.UpkeepTier.HIGH: 0.50,
}

## Default starting capacity (used when no production buildings exist).
## Matches initial gold/wood values in GameState.reset_for_new_game.
const DEFAULT_GOLD_CAPACITY: int = 1000
const DEFAULT_WOOD_CAPACITY: int = 800

## Resource keys (mirrored from GameState.resources for type safety).
const KEY_GOLD: String = "gold"
const KEY_WOOD: String = "wood"
const KEY_FOOD: String = "food"
const KEY_MANA: String = "mana_crystal"
const KEY_SPECIAL: String = "special"

const RESOURCE_KEYS: Array[String] = [KEY_GOLD, KEY_WOOD, KEY_FOOD, KEY_MANA, KEY_SPECIAL]


# ─── Runtime state ──────────────────────────────────────────────────────────

## Population currently in use (sum of unit pop_cost values across army roster).
## Updated by ProductionManager / unit spawn paths.
var population_used: int = 0

## Cached upkeep tier — used to detect threshold crossings and emit signal.
var _current_upkeep_tier: int = GameEnums.UpkeepTier.NONE


func _ready() -> void:
	# Listener: rebroadcast resource changes for capacity recompute hooks.
	EventBus.resource_changed.connect(_on_resource_changed)
	# Listener: building constructed/upgraded changes capacities.
	EventBus.building_constructed.connect(_on_buildings_changed_marker)
	EventBus.building_upgraded.connect(_on_buildings_changed_marker)
	print("[ResourceManager] Initialized. pop_used=%d / cap=%d, upkeep=%s" % [
		population_used, get_population_cap(),
		GameEnums.UpkeepTier.keys()[_current_upkeep_tier],
	])


# ─── Population & Upkeep ────────────────────────────────────────────────────

## Sum of population_provided across all built farms (capped at hard limit).
func get_population_cap() -> int:
	var total: int = 0
	for slot_key: String in GameState.buildings.keys():
		var entry: Dictionary = GameState.buildings[slot_key]
		var building_id: String = String(entry.get("building_id", ""))
		# Only farms count toward pop cap. Identify by id substring.
		if not building_id.contains("farm"):
			continue
		# Building must be built (NORMAL stage). Per-level bonus uses `level`,
		# not `stage` — stage is just an enum (UNDER_CONSTRUCTION/NORMAL/...).
		var stage: int = int(entry.get("stage", 0))
		if stage != GameEnums.BuildingStage.NORMAL:
			continue
		var level: int = int(entry.get("level", 0))
		if level <= 0:
			continue
		var bd: BuildingData = _load_building_data(building_id)
		if bd == null:
			continue
		total += bd.get_population_at(level)
	return mini(total, POPULATION_HARD_CAP)


## Compute upkeep tier from a given population usage.
## Pure function — does not mutate state. Used by tests + tier change check.
static func compute_upkeep_tier(used_pop: int) -> int:
	if used_pop > UPKEEP_HIGH_THRESHOLD:
		return GameEnums.UpkeepTier.HIGH
	if used_pop > UPKEEP_LOW_THRESHOLD:
		return GameEnums.UpkeepTier.LOW
	return GameEnums.UpkeepTier.NONE


## Multiplier applied to gold production per current upkeep tier.
func get_gold_upkeep_multiplier() -> float:
	return UPKEEP_GOLD_MULTIPLIERS.get(_current_upkeep_tier, 1.0)


## Set population currently in use. Emits upkeep_tier_changed if tier shifted.
func set_population_used(new_used: int) -> void:
	new_used = maxi(0, new_used)
	if new_used == population_used:
		return
	population_used = new_used
	_recompute_upkeep_tier_and_emit()


## Add (or remove) population. delta can be negative.
func adjust_population(delta: int) -> void:
	set_population_used(population_used + delta)


func get_current_upkeep_tier() -> int:
	return _current_upkeep_tier


# ─── Capacity ───────────────────────────────────────────────────────────────

## Total storage cap for a resource = sum of capacity provided by all built
## production buildings + the default starting cap.
func get_capacity(resource_type: String) -> int:
	var total: int = 0
	match resource_type:
		KEY_GOLD:
			total = DEFAULT_GOLD_CAPACITY
		KEY_WOOD:
			total = DEFAULT_WOOD_CAPACITY
		_:
			# food/mana/special have no capacity in M2 (uncapped).
			return -1

	for slot_key: String in GameState.buildings.keys():
		var entry: Dictionary = GameState.buildings[slot_key]
		var building_id: String = String(entry.get("building_id", ""))
		var stage: int = int(entry.get("stage", 0))
		if stage != GameEnums.BuildingStage.NORMAL:
			continue
		var level: int = int(entry.get("level", 0))
		if level <= 0:
			continue
		var bd: BuildingData = _load_building_data(building_id)
		if bd == null:
			continue
		match resource_type:
			KEY_GOLD:
				total += bd.get_storage_capacity_gold_at(level)
			KEY_WOOD:
				total += bd.get_storage_capacity_wood_at(level)
	return total


## Returns true when adding `amount` to `resource_type` would exceed capacity.
func would_overflow(resource_type: String, amount: int) -> bool:
	var cap: int = get_capacity(resource_type)
	if cap < 0:
		return false  # uncapped
	var current: int = int(GameState.resources.get(resource_type, 0))
	return (current + amount) > cap


# ─── Mutations ──────────────────────────────────────────────────────────────

## Try to spend a cost dict ({"gold": 100, "wood": 50}).
## Returns true and deducts atomically; false on insufficient funds (no partial spend).
## Emits resource_changed for each key on success.
func try_spend(cost: Dictionary) -> bool:
	if not GameState.has_enough(cost):
		return false
	return GameState.spend(cost)


## Grant resources up to capacity (overflow becomes capped delta).
## summary returned: {"gold": actual_added, "capped_keys": [...]} for offline UI.
func grant_capped(reward: Dictionary) -> Dictionary:
	var actual_added: Dictionary = {}
	var capped_keys: Array[String] = []
	for key: String in reward.keys():
		var requested: int = int(reward[key])
		if requested == 0:
			continue
		var current: int = int(GameState.resources.get(key, 0))
		var cap: int = get_capacity(key)
		var added: int = requested
		if cap >= 0 and current + requested > cap:
			added = maxi(0, cap - current)
			capped_keys.append(key)
		if added <= 0:
			actual_added[key] = 0
			continue
		GameState.resources[key] = current + added
		actual_added[key] = added
		EventBus.resource_changed.emit(key, GameState.resources[key], added)
		if key in capped_keys:
			EventBus.resource_capped.emit(key)
	return {
		"added": actual_added,
		"capped_keys": capped_keys,
	}


## Refund a fraction of a cost dict (used by construction cancellation).
## Default 0.5 = 50% refund per dev plan §3.2 G5 decision.
## Refund is capped at storage capacity (no overflow).
func refund(cost: Dictionary, fraction: float = 0.5) -> Dictionary:
	var refund_dict: Dictionary = {}
	for key: String in cost.keys():
		refund_dict[key] = int(floor(float(cost[key]) * fraction))
	return grant_capped(refund_dict)


## Direct read.
func get_amount(resource_type: String) -> int:
	return int(GameState.resources.get(resource_type, 0))


# ─── Internal ───────────────────────────────────────────────────────────────

func _recompute_upkeep_tier_and_emit() -> void:
	var new_tier: int = compute_upkeep_tier(population_used)
	if new_tier == _current_upkeep_tier:
		return
	var old_tier: int = _current_upkeep_tier
	_current_upkeep_tier = new_tier
	EventBus.upkeep_tier_changed.emit(new_tier, old_tier)


func _on_resource_changed(_type: String, _new_amount: int, _delta: int) -> void:
	# Currently a no-op. Reserved for future "auto-cap-resource on overflow"
	# behavior; ProductionManager already routes through grant_capped.
	pass


func _on_buildings_changed_marker(_building_id: String, _arg) -> void:
	# Building set changed → capacity may have grown or pop cap may have changed.
	# Re-emit capacity-related signals if needed in the future. For M2 we just
	# recompute upkeep (in case farm count changed pop dynamics).
	_recompute_upkeep_tier_and_emit()


## Load BuildingData by id from resources/buildings/{race}/{id}.tres.
## Returns null if missing — callers must null-check.
func _load_building_data(building_id: String) -> BuildingData:
	# building_id format: "{role}_{race}", e.g. "farm_human", "hq_human".
	var parts: PackedStringArray = building_id.rsplit("_", true, 1)
	if parts.size() < 2:
		return null
	var race: String = parts[1]
	var path: String = "res://resources/buildings/%s/%s.tres" % [race, building_id]
	if not ResourceLoader.exists(path):
		return null
	return load(path) as BuildingData
