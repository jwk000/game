extends RefCounted
class_name AbilityInstance
##
## AbilityInstance - Runtime instance of an ability bound to a single caster.
##
## Holds state that AbilityData (Resource) doesn't:
##   - cooldown_remaining (counts down each tick)
##   - current_level     (1..max_level, advanced by hero level-up later)
##
## Owned by AbilityRegistry on the caster unit. NOT a Node — purely data + logic.
##
## Reference:
##   - docs/06-combat-skills/README.md §6.3 (Ability framework)
##   - scripts/abilities/ability_data.gd (Resource side)
##

## Result of a try_cast() call.
enum CastResult {
	SUCCESS = 0,
	FAILED_ON_COOLDOWN = 1,
	FAILED_NO_MP = 2,
	FAILED_INVALID_TARGET = 3,
	FAILED_OUT_OF_RANGE = 4,
	FAILED_CASTER_DEAD = 5,
	FAILED_PASSIVE_NOT_CASTABLE = 6,  # Tried to actively cast a passive ability
	FAILED_NULL_DATA = 7,              # data field is null (configuration bug)
}

## Map a CastResult to a short reason string for EventBus.ability_failed signal.
const REASON_LABELS := {
	CastResult.FAILED_ON_COOLDOWN:        "on_cooldown",
	CastResult.FAILED_NO_MP:              "no_mp",
	CastResult.FAILED_INVALID_TARGET:     "invalid_target",
	CastResult.FAILED_OUT_OF_RANGE:       "out_of_range",
	CastResult.FAILED_CASTER_DEAD:        "caster_dead",
	CastResult.FAILED_PASSIVE_NOT_CASTABLE: "passive",
	CastResult.FAILED_NULL_DATA:          "null_data",
}


# ─── State ───────────────────────────────────────────────────────────────────

## Static definition (Resource).
var data: AbilityData = null

## The unit this ability is attached to. Weak ref via Object reference.
## NOTE: caster lifetime is managed by SceneTree; we just stop using it once dead.
var caster: Node = null

## Seconds remaining until next cast. 0 = ready.
var cooldown_remaining: float = 0.0

## Current ability level (1-indexed). Used by AbilityData.get_*_at().
var current_level: int = 1


# ─── Construction ────────────────────────────────────────────────────────────

func _init(p_data: AbilityData = null, p_caster: Node = null, p_level: int = 1) -> void:
	data = p_data
	caster = p_caster
	current_level = p_level
	cooldown_remaining = 0.0


# ─── Queries ─────────────────────────────────────────────────────────────────

## Whether the ability can currently be cast (cooldown clear, caster alive, etc.).
## Does NOT check target validity (call try_cast for that).
func is_ready() -> bool:
	if data == null:
		return false
	if caster == null or not is_instance_valid(caster):
		return false
	if data.is_passive:
		return false  # Passive abilities are never "cast" — they're always on
	if cooldown_remaining > 0.0:
		return false
	if not _caster_alive():
		return false
	return true


func get_current_cooldown_total() -> float:
	if data == null:
		return 0.0
	return data.get_cooldown_at(current_level)


## Cooldown progress as a fraction [0..1] where 1 = fully ready, 0 = just cast.
func get_cooldown_fraction() -> float:
	var total := get_current_cooldown_total()
	if total <= 0.0:
		return 1.0
	return clampf(1.0 - (cooldown_remaining / total), 0.0, 1.0)


# ─── Lifecycle ───────────────────────────────────────────────────────────────

## Decrement cooldown. Caller (AbilityRegistry) is responsible for calling this
## once per physics tick (or scaled by TimeManager).
func tick(delta: float) -> void:
	if cooldown_remaining > 0.0:
		cooldown_remaining = maxf(0.0, cooldown_remaining - delta)


## Reset cooldown to the full duration for current_level. Called after a successful
## cast.
func start_cooldown() -> void:
	cooldown_remaining = get_current_cooldown_total()


# ─── Try-Cast (validation only — caller does effect resolution) ──────────────

## Attempt to cast. Validates: cooldown, MP, caster alive, target type, range.
## Does NOT resolve effects (no damage/heal/buff yet). Caller (eventually
## AbilityResolver in T112) is responsible for the actual game effect.
##
## Side effects on SUCCESS:
##   - MP is deducted from caster (if max_mp > 0 and mp_cost > 0)
##   - cooldown is started
##   - EventBus.ability_cast is emitted
##
## Side effects on FAILED:
##   - EventBus.ability_failed is emitted (no MP deduction, no cooldown change)
##
## target: depends on data.target_type:
##   - SELF / NO_TARGET     → target ignored, may be null
##   - ALLY / ENEMY / ANY_UNIT → must be a UnitBase (or null = invalid)
##   - GROUND_POINT         → must be a Vector2 (or any non-null Variant for now)
func try_cast(target: Variant = null) -> CastResult:
	# ── Pre-flight: structural checks ───────────────────────────────────────
	if data == null:
		_emit_failed("null_data")
		return CastResult.FAILED_NULL_DATA

	if data.is_passive:
		_emit_failed(REASON_LABELS[CastResult.FAILED_PASSIVE_NOT_CASTABLE])
		return CastResult.FAILED_PASSIVE_NOT_CASTABLE

	if caster == null or not is_instance_valid(caster):
		_emit_failed(REASON_LABELS[CastResult.FAILED_CASTER_DEAD])
		return CastResult.FAILED_CASTER_DEAD

	if not _caster_alive():
		_emit_failed(REASON_LABELS[CastResult.FAILED_CASTER_DEAD])
		return CastResult.FAILED_CASTER_DEAD

	if cooldown_remaining > 0.0:
		_emit_failed(REASON_LABELS[CastResult.FAILED_ON_COOLDOWN])
		return CastResult.FAILED_ON_COOLDOWN

	# ── MP check ────────────────────────────────────────────────────────────
	var mp_needed: int = data.get_mp_cost_at(current_level)
	if mp_needed > 0:
		var current_mp: int = caster.get("current_mp") if "current_mp" in caster else 0
		if current_mp < mp_needed:
			_emit_failed(REASON_LABELS[CastResult.FAILED_NO_MP])
			return CastResult.FAILED_NO_MP

	# ── Target validation ───────────────────────────────────────────────────
	var target_check := _validate_target(target)
	if target_check != CastResult.SUCCESS:
		_emit_failed(REASON_LABELS[target_check])
		return target_check

	# ── All checks passed: commit cast ──────────────────────────────────────
	if mp_needed > 0 and "current_mp" in caster:
		caster.current_mp = maxi(0, caster.current_mp - mp_needed)

	start_cooldown()

	# Apply effects (damage/heal/buffs) — added in T112 integration.
	_resolve_effects(target)

	# Emit signal: targets array shape depends on target type.
	var targets_array: Array = []
	if target != null:
		targets_array = [target]
	_emit_cast(targets_array)

	return CastResult.SUCCESS


# ─── Effect Resolution (T112 integration) ────────────────────────────────────

## Apply primary_value (damage/heal) and applies_buffs[] to the appropriate
## recipient based on target_type. Called after a successful try_cast.
##
## Recipient resolution:
##   SELF / NO_TARGET → caster
##   ALLY / ALLY_INCLUDING_SELF → target (treat as heal/buff source)
##   ENEMY → target (treat as damage/debuff source)
##   GROUND_POINT → not implemented yet (AoE resolution deferred to T113 VFX/T120 UX)
##
## primary_value interpretation depends on target type and BuffData category
## of any applied buffs:
##   ENEMY + primary_value > 0 → deal damage to target
##   ALLY  + primary_value > 0 → heal target
##   SELF  + primary_value > 0 → heal caster (self-heal abilities)
func _resolve_effects(target: Variant) -> void:
	if data == null or caster == null:
		return

	var recipient: Node = _resolve_recipient(target)
	if recipient == null:
		# AoE / GROUND_POINT casts have no single recipient (handled by T113).
		# Still apply self-buffs (e.g. caster-AoE channelers) — but for now skip.
		return

	var primary: float = _get_primary_value()

	# Apply numeric effect.
	if primary > 0.0:
		match data.target_type:
			GameEnums.TargetType.ENEMY:
				if recipient.has_method("take_damage"):
					recipient.take_damage(int(round(primary)), caster)
			GameEnums.TargetType.ALLY, \
			GameEnums.TargetType.ALLY_INCLUDING_SELF, \
			GameEnums.TargetType.SELF, \
			GameEnums.TargetType.NO_TARGET:
				if recipient.has_method("heal"):
					recipient.heal(int(round(primary)), caster)
			_:
				pass  # ANY_UNIT/GROUND_POINT: ambiguous, skip

	# Apply buffs.
	if not data.applies_buffs.is_empty():
		_apply_buffs_to(recipient)


## Pick the buff recipient based on target_type.
func _resolve_recipient(target: Variant) -> Node:
	match data.target_type:
		GameEnums.TargetType.SELF, GameEnums.TargetType.NO_TARGET:
			return caster
		GameEnums.TargetType.ALLY, \
		GameEnums.TargetType.ALLY_INCLUDING_SELF, \
		GameEnums.TargetType.ENEMY, \
		GameEnums.TargetType.ANY_UNIT:
			return target if target is Node else null
		_:
			return null  # GROUND_POINT not yet supported


## Apply each entry in data.applies_buffs[] to the recipient via its
## BuffManager (if present).
##
## Uses get() rather than `in` + dot access so this works for both declared
## `buffs` properties (UnitBase) and dynamically-set fields (test fakes).
func _apply_buffs_to(recipient: Node) -> void:
	if recipient == null or not is_instance_valid(recipient):
		return
	var bm: Variant = recipient.get("buffs")
	if bm == null or not (bm is BuffManager):
		return  # recipient has no BuffManager — skip silently
	for entry in data.applies_buffs:
		if entry == null:
			continue
		if not (entry is BuffData):
			continue
		(bm as BuffManager).apply_buff(entry as BuffData, caster)


## Read primary_value at current_level (1-indexed). Defaults to 0 if unset.
func _get_primary_value() -> float:
	if data == null:
		return 0.0
	if data.primary_value.is_empty():
		return 0.0
	var idx: int = clampi(current_level - 1, 0, data.primary_value.size() - 1)
	return data.primary_value[idx]


# ─── Validation helpers ──────────────────────────────────────────────────────

func _validate_target(target: Variant) -> CastResult:
	match data.target_type:
		GameEnums.TargetType.SELF:
			# Target is implicit (the caster). Always valid.
			return CastResult.SUCCESS

		GameEnums.TargetType.NO_TARGET:
			# Self-cast or AOE-around-caster. Always valid (no target to check).
			return CastResult.SUCCESS

		GameEnums.TargetType.GROUND_POINT:
			# Need a point (Vector2). Range check only if cast_range > 0.
			if target == null:
				return CastResult.FAILED_INVALID_TARGET
			if data.cast_range > 0 and target is Vector2:
				if not _within_cast_range_pos(target):
					return CastResult.FAILED_OUT_OF_RANGE
			return CastResult.SUCCESS

		GameEnums.TargetType.ALLY, \
		GameEnums.TargetType.ALLY_INCLUDING_SELF, \
		GameEnums.TargetType.ENEMY, \
		GameEnums.TargetType.ANY_UNIT:
			if target == null or not is_instance_valid(target):
				return CastResult.FAILED_INVALID_TARGET
			# Faction validation
			if not _faction_matches_target_type(target):
				return CastResult.FAILED_INVALID_TARGET
			# Target must be alive
			if target.has_method("is_alive") and not target.is_alive():
				return CastResult.FAILED_INVALID_TARGET
			# Range check
			if data.cast_range > 0:
				if not _within_cast_range_unit(target):
					return CastResult.FAILED_OUT_OF_RANGE
			return CastResult.SUCCESS

	# Unknown target_type → treat as invalid (defensive).
	return CastResult.FAILED_INVALID_TARGET


func _faction_matches_target_type(target: Node) -> bool:
	if not ("faction" in target):
		return false  # no faction = neutral/structure, treat as invalid for typed targets
	var caster_faction = caster.get("faction") if "faction" in caster else null
	var target_faction = target.faction
	match data.target_type:
		GameEnums.TargetType.ALLY:
			return target_faction == caster_faction and target != caster
		GameEnums.TargetType.ALLY_INCLUDING_SELF:
			return target_faction == caster_faction
		GameEnums.TargetType.ENEMY:
			return target_faction != caster_faction \
				and target_faction != GameEnums.Faction.NEUTRAL
		GameEnums.TargetType.ANY_UNIT:
			return true
		_:
			return false


func _within_cast_range_unit(target: Node) -> bool:
	if not (caster is Node2D) or not (target is Node2D):
		return true  # Headless/no-position context: skip range check
	var caster_pos: Vector2 = (caster as Node2D).global_position
	var target_pos: Vector2 = (target as Node2D).global_position
	var dist_px: float = caster_pos.distance_to(target_pos)
	# cast_range is in tiles; HexGrid.DEFAULT_TILE_SIZE px/tile.
	# v0.0.5: was hardcoded 32; now follows tile_size constant.
	var range_px: float = float(data.cast_range) * HexGrid.DEFAULT_TILE_SIZE
	return dist_px <= range_px


func _within_cast_range_pos(point: Vector2) -> bool:
	if not (caster is Node2D):
		return true
	var caster_pos: Vector2 = (caster as Node2D).global_position
	var dist_px: float = caster_pos.distance_to(point)
	var range_px: float = float(data.cast_range) * HexGrid.DEFAULT_TILE_SIZE
	return dist_px <= range_px


func _caster_alive() -> bool:
	if caster == null or not is_instance_valid(caster):
		return false
	if caster.has_method("is_alive"):
		return caster.is_alive()
	return true  # No is_alive() = assume alive (defensive default)


# ─── Signal emission ─────────────────────────────────────────────────────────

func _emit_cast(targets: Array) -> void:
	var bus := _get_event_bus()
	if bus != null:
		bus.ability_cast.emit(caster, str(data.ability_id), targets)


func _emit_failed(reason: String) -> void:
	var bus := _get_event_bus()
	if bus != null:
		var aid := str(data.ability_id) if data != null else ""
		bus.ability_failed.emit(caster, aid, reason)


func _get_event_bus() -> Node:
	# In headless mode (unit tests with no SceneTree), Engine has no main loop.
	if Engine.get_main_loop() == null:
		return null
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	return tree.root.get_node_or_null("/root/EventBus")


# ─── Debug ───────────────────────────────────────────────────────────────────

func _to_string() -> String:
	if data == null:
		return "[AbilityInstance(null)]"
	return "[AbilityInstance %s lvl=%d cd=%.2f/%.2f]" % [
		data.ability_id, current_level,
		cooldown_remaining, get_current_cooldown_total(),
	]
