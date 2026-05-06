extends RefCounted
class_name BuffInstance
##
## BuffInstance - Runtime instance of a buff/debuff bound to a target unit.
##
## Wraps a BuffData (immutable template) + per-application state:
##   - source: the unit that applied this buff (for same-source/diff-source rules)
##   - target: the unit this buff is on
##   - remaining_sec: countdown to expiration (-1 = permanent)
##   - tick_accum: accumulator for periodic ticks (DOT/HOT)
##   - stacks: current stack count (1..max_stacks)
##
## Lifetime & ownership:
##   Owned by BuffManager (per-target). Created via apply_buff and freed on
##   expiration / dispel / target death. Not a Node — pure data.
##
## Reference: docs/06-combat-skills/README.md §6.4.2 (stacking rules)
##

# ─── Static config (from BuffData) ──────────────────────────────────────────

var data: BuffData = null

# ─── Per-application state ──────────────────────────────────────────────────

## Unit that applied this buff. May differ from target for debuffs.
## Used for same-source rule matching. May be null (e.g. environmental DOT).
var source: WeakRef = null

## Unit this buff is on. Must be alive for buff to do anything useful.
## Held weakly; if target is freed, BuffManager will detect & cleanup.
var target: WeakRef = null

## Time until expiration. -1 = permanent (auras).
var remaining_sec: float = 0.0

## Accumulator for periodic ticks. When >= data.tick_interval_sec, fires a tick
## and subtracts the interval. Reset to 0 on apply.
var tick_accum: float = 0.0

## Current stack count. Starts at 1; incremented per stacking rule.
var stacks: int = 1

## Cached effective values (sum/product over stacks). Recalculated on stack change.
## BuffManager queries these for stat modifiers (movement speed, etc.).
var effective_primary: float = 0.0
var effective_secondary: float = 0.0


# ─── Construction ────────────────────────────────────────────────────────────

func _init(p_data: BuffData = null, p_target: Node = null, p_source: Node = null) -> void:
	data = p_data
	if p_target != null:
		target = weakref(p_target)
	if p_source != null:
		source = weakref(p_source)
	if data != null:
		remaining_sec = data.duration_sec  # -1 stays as -1 (permanent)
		stacks = 1
		_recompute_effective()


# ─── Queries ─────────────────────────────────────────────────────────────────

func is_expired() -> bool:
	# Permanent buffs (duration_sec < 0) never expire by timer.
	if data == null:
		return true
	if data.duration_sec < 0.0:
		return false
	return remaining_sec <= 0.0


func is_permanent() -> bool:
	return data != null and data.duration_sec < 0.0


func get_target() -> Node:
	if target == null:
		return null
	var t = target.get_ref()
	return t if t is Node else null


func get_source() -> Node:
	if source == null:
		return null
	var s = source.get_ref()
	return s if s is Node else null


func has_same_source(other_source: Node) -> bool:
	if other_source == null and source == null:
		return true
	var s = get_source()
	return s != null and s == other_source


# ─── Stacking ────────────────────────────────────────────────────────────────

## Refresh duration to full (for SameSourceRule.REFRESH and TAKE_MAX rule).
## Does NOT increase stacks.
func refresh() -> void:
	if data == null:
		return
	remaining_sec = data.duration_sec


## Increase stack count by 1 (capped at data.max_stacks). Returns true if
## stack actually increased, false if already at cap.
## Recomputes effective values and refreshes duration (most stacking rules
## want fresh duration on re-apply).
func add_stack() -> bool:
	if data == null:
		return false
	if stacks >= data.max_stacks:
		# At cap — refresh duration but don't increment.
		refresh()
		return false
	stacks += 1
	_recompute_effective()
	refresh()
	return true


## Set stacks to an explicit count (used by REPLACE rule and tests).
## Clamped to [1, max_stacks].
func set_stacks(n: int) -> void:
	if data == null:
		return
	stacks = clampi(n, 1, data.max_stacks)
	_recompute_effective()


# ─── Tick ────────────────────────────────────────────────────────────────────

## Decrement remaining duration and accumulate tick time.
## Returns true if a tick should fire this frame.
##
## Caller (BuffManager) is responsible for actually applying tick effects
## (DOT damage / HOT heal) — this method only manages timing.
func tick(delta: float) -> bool:
	if data == null:
		return false

	# Permanent buffs don't decrement duration but still tick if interval > 0.
	if not is_permanent():
		remaining_sec = maxf(0.0, remaining_sec - delta)

	# No tick interval → no periodic firing.
	if data.tick_interval_sec <= 0.0:
		return false

	tick_accum += delta
	if tick_accum >= data.tick_interval_sec:
		tick_accum -= data.tick_interval_sec
		return true
	return false


# ─── Effective Values ────────────────────────────────────────────────────────

## Recompute effective_primary/secondary based on current stacks and
## diff_source_rule.
##
## Note: these are PER-INSTANCE effective values. BuffManager is responsible
## for combining across multiple instances of the same buff_id from different
## sources (which is where ADDITIVE/MULTIPLICATIVE rules apply).
##
## For STACK_INSTANCES (DOT): each instance is independent; effective = base.
## For ADDITIVE: effective = base * stacks (capped).
## For MULTIPLICATIVE: effective = base (combined externally).
## For TAKE_MAX: effective = base.
func _recompute_effective() -> void:
	if data == null:
		effective_primary = 0.0
		effective_secondary = 0.0
		return

	match data.diff_source_rule:
		BuffData.DiffSourceRule.STACK_ADDITIVE:
			effective_primary = data.primary_value * float(stacks)
			effective_secondary = data.secondary_value * float(stacks)
			# Apply cap if set.
			if data.stack_cap >= 0.0:
				effective_primary = minf(effective_primary, data.stack_cap)
				effective_secondary = minf(effective_secondary, data.stack_cap)
		_:
			effective_primary = data.primary_value
			effective_secondary = data.secondary_value


# ─── Debug ───────────────────────────────────────────────────────────────────

func _to_string() -> String:
	if data == null:
		return "[BuffInstance <null data>]"
	var dur_str: String
	if is_permanent():
		dur_str = "perma"
	else:
		dur_str = "%.1fs" % remaining_sec
	return "[BuffInstance %s stacks=%d/%d rem=%s]" % [
		data.buff_id, stacks, data.max_stacks, dur_str,
	]
