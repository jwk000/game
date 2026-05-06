extends RefCounted
class_name BuffManager
##
## BuffManager - Per-unit buff/debuff collection and stacking authority.
##
## One BuffManager per UnitBase. Holds zero-or-more BuffInstance grouped by
## buff_id. Enforces the stacking rules from GDD §6.4.2:
##
##   - Same source re-apply:
##       REFRESH  → reset duration on the existing instance
##       IGNORE   → discard the new application
##       REPLACE  → drop existing & add new (level-up scenario)
##
##   - Different source re-apply:
##       STACK_ADDITIVE     → numeric add (armor break ×2 = -10 capped at -8)
##       STACK_MULTIPLICATIVE → multipliers (1.3 × 1.3 = 1.69)
##       TAKE_MAX           → only the strongest active (slow / stun / shield)
##       STACK_INSTANCES    → each cast is a separate instance, capped (DOT max 5)
##
## The manager also drives tick scheduling for DOT/HOT and emits EventBus
## signals (buff_applied / buff_removed / buff_stack_changed / buff_tick).
##
## Reference: docs/06-combat-skills/README.md §6.4
##

# id (StringName) → Array[BuffInstance] (one entry for non-stacking, multiple for STACK_INSTANCES)
var _buffs: Dictionary = {}

## The unit this manager belongs to (target of all contained buffs).
var owner_unit: Node = null


# ─── Construction ────────────────────────────────────────────────────────────

func _init(p_owner: Node = null) -> void:
	owner_unit = p_owner


# ─── Application ─────────────────────────────────────────────────────────────

## Apply a buff to owner_unit. Resolves stacking rules based on whether an
## instance with the same buff_id from the same source already exists.
## Returns the resulting (new or modified) BuffInstance, or null if rejected
## (e.g. SAME_SOURCE.IGNORE rule).
func apply_buff(p_data: BuffData, p_source: Node = null) -> BuffInstance:
	if p_data == null:
		push_error("[BuffManager] apply_buff: p_data is null")
		return null
	if p_data.buff_id == &"":
		push_error("[BuffManager] apply_buff: buff_id is empty on %s" % str(p_data))
		return null

	var instances: Array = _buffs.get(p_data.buff_id, [])

	# First application of this buff_id: just add it.
	if instances.is_empty():
		var inst := BuffInstance.new(p_data, owner_unit, p_source)
		_buffs[p_data.buff_id] = [inst]
		_emit_applied(inst)
		return inst

	# Look for an existing instance from the same source.
	var same_source_inst: BuffInstance = null
	for entry in instances:
		var bi: BuffInstance = entry as BuffInstance
		if bi.has_same_source(p_source):
			same_source_inst = bi
			break

	# ── Same-source path ────────────────────────────────────────────────────
	if same_source_inst != null:
		match p_data.same_source_rule:
			BuffData.SameSourceRule.REFRESH:
				same_source_inst.refresh()
				return same_source_inst
			BuffData.SameSourceRule.IGNORE:
				return null
			BuffData.SameSourceRule.REPLACE:
				instances.erase(same_source_inst)
				_emit_removed(same_source_inst, &"replaced")
				var fresh := BuffInstance.new(p_data, owner_unit, p_source)
				instances.append(fresh)
				_emit_applied(fresh)
				return fresh

	# ── Different-source path ───────────────────────────────────────────────
	match p_data.diff_source_rule:
		BuffData.DiffSourceRule.STACK_ADDITIVE, \
		BuffData.DiffSourceRule.STACK_MULTIPLICATIVE:
			# Single shared instance accumulates stacks.
			var primary: BuffInstance = instances[0] as BuffInstance
			primary.add_stack()  # caps at max_stacks; refreshes duration
			_emit_stack_changed(primary)
			return primary

		BuffData.DiffSourceRule.TAKE_MAX:
			# Keep only the strongest (longest remaining or highest primary).
			var primary2: BuffInstance = instances[0] as BuffInstance
			# Compare primary_value (e.g. 50% slow vs 30% slow → keep 50%).
			# Tie-breaker: refresh duration on existing.
			if p_data.primary_value > primary2.data.primary_value:
				instances.erase(primary2)
				_emit_removed(primary2, &"superseded")
				var stronger := BuffInstance.new(p_data, owner_unit, p_source)
				instances.append(stronger)
				_emit_applied(stronger)
				return stronger
			else:
				primary2.refresh()
				return primary2

		BuffData.DiffSourceRule.STACK_INSTANCES:
			# Each cast = separate independent instance, cap at max_stacks.
			if instances.size() >= p_data.max_stacks:
				# Drop oldest, append newest (FIFO).
				var oldest: BuffInstance = instances[0] as BuffInstance
				instances.pop_front()
				_emit_removed(oldest, &"stack_overflow")
			var new_inst := BuffInstance.new(p_data, owner_unit, p_source)
			instances.append(new_inst)
			_emit_applied(new_inst)
			return new_inst

	return null  # unreachable


# ─── Removal / Dispel ────────────────────────────────────────────────────────

## Remove all instances of a specific buff_id. Returns count removed.
## Used by death cleanup, area-clear effects.
func remove_buff(buff_id: StringName) -> int:
	if not _buffs.has(buff_id):
		return 0
	var arr: Array = _buffs[buff_id]
	var n := arr.size()
	for entry in arr:
		_emit_removed(entry as BuffInstance, &"removed")
	_buffs.erase(buff_id)
	return n


## Dispel all dispellable buffs (or only debuffs / only buffs based on filter).
## Returns count removed.
##
## p_filter:
##   0 = all dispellable
##   1 = only debuffs (cleanse)
##   2 = only buffs (purge)
func dispel_all(p_filter: int = 0) -> int:
	var removed: int = 0
	var ids_to_clear: Array = []
	for buff_id in _buffs.keys():
		var arr: Array = _buffs[buff_id]
		var keep: Array = []
		for entry in arr:
			var bi: BuffInstance = entry as BuffInstance
			if not bi.data.is_dispellable:
				keep.append(bi)
				continue
			match p_filter:
				1:  # only debuffs
					if not bi.data.is_debuff:
						keep.append(bi)
						continue
				2:  # only buffs
					if bi.data.is_debuff:
						keep.append(bi)
						continue
			# Dispel this one.
			_emit_removed(bi, &"dispelled")
			removed += 1
		if keep.is_empty():
			ids_to_clear.append(buff_id)
		else:
			_buffs[buff_id] = keep
	for id in ids_to_clear:
		_buffs.erase(id)
	return removed


# ─── Queries ─────────────────────────────────────────────────────────────────

func has_buff(buff_id: StringName) -> bool:
	return _buffs.has(buff_id) and not (_buffs[buff_id] as Array).is_empty()


## Get the first (representative) instance of a buff_id, or null.
## For STACK_INSTANCES buffs, this returns the oldest active instance.
func get_buff(buff_id: StringName) -> BuffInstance:
	if not _buffs.has(buff_id):
		return null
	var arr: Array = _buffs[buff_id]
	return arr[0] if not arr.is_empty() else null


## Return all instances of a buff_id (mostly relevant for STACK_INSTANCES).
func get_all_buffs(buff_id: StringName) -> Array:
	if not _buffs.has(buff_id):
		return []
	return (_buffs[buff_id] as Array).duplicate()


## Total stack count for a buff_id (sums stacks across all instances of that id).
## For STACK_ADDITIVE/MULTIPLICATIVE: == single instance's stacks.
## For STACK_INSTANCES (DOT): == number of active instances.
func get_total_stacks(buff_id: StringName) -> int:
	if not _buffs.has(buff_id):
		return 0
	var total: int = 0
	for entry in _buffs[buff_id]:
		total += (entry as BuffInstance).stacks
	return total


## Total active buff count (across all buff_ids).
func size() -> int:
	var total: int = 0
	for arr in _buffs.values():
		total += (arr as Array).size()
	return total


func get_all_buff_ids() -> Array:
	return _buffs.keys()


## True if any active buff has the `stuns`/`silences`/`roots`/etc. flag.
## Used by UnitBase / AbilityInstance for control-effect checks.
func has_control_flag(flag: StringName) -> bool:
	for arr in _buffs.values():
		for entry in arr:
			var bi: BuffInstance = entry as BuffInstance
			if bi.data == null:
				continue
			match flag:
				&"stuns":
					if bi.data.stuns: return true
				&"silences":
					if bi.data.silences: return true
				&"roots":
					if bi.data.roots: return true
				&"disarms":
					if bi.data.disarms: return true
				&"invuln":
					if bi.data.grants_invuln: return true
				&"magic_immune":
					if bi.data.grants_magic_immune: return true
				&"stealth":
					if bi.data.grants_stealth: return true
	return false


# ─── Aggregate Stat Multipliers ──────────────────────────────────────────────
# These let UnitBase ask "what's my current effective movement speed multiplier
# given all active buffs?" The combination rules per GDD §6.4.2:
#   - HASTE-like (multipliers > 1.0) and SLOW-like (< 1.0) compose multiplicatively.
#   - Flat armor / hp_regen sum additively.

func get_move_speed_multiplier() -> float:
	var m: float = 1.0
	for arr in _buffs.values():
		for entry in arr:
			var bi: BuffInstance = entry as BuffInstance
			if bi.data == null: continue
			m *= bi.data.move_speed_multiplier
	return m


func get_attack_speed_multiplier() -> float:
	var m: float = 1.0
	for arr in _buffs.values():
		for entry in arr:
			var bi: BuffInstance = entry as BuffInstance
			if bi.data == null: continue
			m *= bi.data.attack_speed_multiplier
	return m


func get_damage_dealt_multiplier() -> float:
	var m: float = 1.0
	for arr in _buffs.values():
		for entry in arr:
			var bi: BuffInstance = entry as BuffInstance
			if bi.data == null: continue
			m *= bi.data.damage_dealt_multiplier
	return m


func get_damage_taken_multiplier() -> float:
	var m: float = 1.0
	for arr in _buffs.values():
		for entry in arr:
			var bi: BuffInstance = entry as BuffInstance
			if bi.data == null: continue
			m *= bi.data.damage_taken_multiplier
	return m


func get_armor_modifier() -> int:
	var total: int = 0
	for arr in _buffs.values():
		for entry in arr:
			var bi: BuffInstance = entry as BuffInstance
			if bi.data == null: continue
			total += bi.data.armor_modifier
	return total


func get_hp_regen_per_sec() -> float:
	var total: float = 0.0
	for arr in _buffs.values():
		for entry in arr:
			var bi: BuffInstance = entry as BuffInstance
			if bi.data == null: continue
			total += bi.data.hp_regen_per_sec
	return total


# ─── Tick ────────────────────────────────────────────────────────────────────

## Drive duration countdown + DOT/HOT ticks for all active buffs.
## Removes expired instances. Called by UnitBase._physics_process via TimeManager
## scaling.
##
## Returns the number of buffs removed this tick (0 most frames).
func tick(delta: float) -> int:
	if _buffs.is_empty():
		return 0

	var removed_count: int = 0
	var ids_to_clear: Array = []
	# Iterate a snapshot of keys so we can mutate the dict.
	for buff_id in _buffs.keys():
		var arr: Array = _buffs[buff_id]
		var keep: Array = []
		for entry in arr:
			var bi: BuffInstance = entry as BuffInstance

			# Tick duration & periodic effect timer.
			var should_tick: bool = bi.tick(delta)
			if should_tick:
				_apply_periodic_effect(bi)
				_emit_tick(bi)

			# Apply continuous (per-frame) HP regen from hp_regen_per_sec.
			# This is separate from interval-based DOT/HOT (primary_value).
			if bi.data.hp_regen_per_sec != 0.0 and owner_unit != null:
				_apply_hp_regen(bi, delta)

			# Check for expiration.
			if bi.is_expired():
				_emit_removed(bi, &"expired")
				_tick_index_cache.erase(bi)
				removed_count += 1
				continue

			keep.append(bi)

		if keep.is_empty():
			ids_to_clear.append(buff_id)
		else:
			_buffs[buff_id] = keep

	for id in ids_to_clear:
		_buffs.erase(id)

	return removed_count


# ─── Periodic Effect Application ─────────────────────────────────────────────

## Apply one tick of DOT/HOT to owner_unit based on buff category.
## Called from tick() when BuffInstance.tick() returns true.
##
## DOT (primary_value > 0) → take_damage from buff source
## HOT (primary_value > 0 with category HOT) → heal
func _apply_periodic_effect(bi: BuffInstance) -> void:
	if bi == null or bi.data == null or owner_unit == null:
		return
	if not owner_unit.has_method("is_alive") or not owner_unit.is_alive():
		return

	var amount: float = bi.effective_primary
	if amount <= 0.0:
		return

	match bi.data.category:
		GameEnums.BuffCategory.DOT:
			if owner_unit.has_method("take_damage"):
				owner_unit.take_damage(int(round(amount)), bi.get_source())
		GameEnums.BuffCategory.HOT:
			if owner_unit.has_method("heal"):
				owner_unit.heal(int(round(amount)), bi.get_source())
		_:
			pass  # Other categories don't tick.


## Apply continuous HP regen (hp_regen_per_sec) for one frame's delta.
## Accumulates fractional HP per buff instance to avoid losing sub-1 regen.
var _hp_regen_accum: Dictionary = {}  # BuffInstance → float

func _apply_hp_regen(bi: BuffInstance, delta: float) -> void:
	if owner_unit == null:
		return
	var key := bi
	var acc: float = _hp_regen_accum.get(key, 0.0) + bi.data.hp_regen_per_sec * delta
	if acc >= 1.0 or acc <= -1.0:
		var whole: int = int(acc)
		acc -= float(whole)
		if whole > 0 and owner_unit.has_method("heal"):
			owner_unit.heal(whole, bi.get_source())
		elif whole < 0 and owner_unit.has_method("take_damage"):
			owner_unit.take_damage(-whole, bi.get_source())
	_hp_regen_accum[key] = acc


# ─── EventBus emission helpers ───────────────────────────────────────────────

func _emit_applied(bi: BuffInstance) -> void:
	if bi == null or bi.data == null:
		return
	if Engine.get_main_loop() == null:
		return  # headless / no SceneTree (unit tests)
	if EventBus == null:
		return
	if EventBus.has_signal(&"buff_applied"):
		# Signature: (target: Node, buff_id: String, duration: float)
		EventBus.buff_applied.emit(owner_unit, String(bi.data.buff_id), bi.data.duration_sec)


# reason is informational only (logged), not part of EventBus signature.
func _emit_removed(bi: BuffInstance, _reason: StringName) -> void:
	if bi == null or bi.data == null:
		return
	if Engine.get_main_loop() == null:
		return
	if EventBus == null:
		return
	if EventBus.has_signal(&"buff_removed"):
		# Signature: (target: Node, buff_id: String)
		EventBus.buff_removed.emit(owner_unit, String(bi.data.buff_id))


func _emit_stack_changed(bi: BuffInstance) -> void:
	if bi == null or bi.data == null:
		return
	if Engine.get_main_loop() == null:
		return
	if EventBus == null:
		return
	if EventBus.has_signal(&"buff_stack_changed"):
		# Signature: (target: Node, buff_id: String, stacks: int)
		EventBus.buff_stack_changed.emit(owner_unit, String(bi.data.buff_id), bi.stacks)


# Tracks tick index per BuffInstance for the buff_tick signal payload.
var _tick_index_cache: Dictionary = {}  # BuffInstance → int

func _emit_tick(bi: BuffInstance) -> void:
	if bi == null or bi.data == null:
		return
	# Increment per-instance tick counter regardless of EventBus availability
	# (so logic stays consistent between headless and runtime).
	var idx: int = _tick_index_cache.get(bi, 0) + 1
	_tick_index_cache[bi] = idx
	if Engine.get_main_loop() == null:
		return
	if EventBus == null:
		return
	if EventBus.has_signal(&"buff_tick"):
		# Signature: (target: Node, buff_id: String, tick_index: int)
		EventBus.buff_tick.emit(owner_unit, String(bi.data.buff_id), idx)


# ─── Debug ───────────────────────────────────────────────────────────────────

func _to_string() -> String:
	return "[BuffManager owner=%s buffs=%s]" % [
		owner_unit.name if owner_unit != null else "<null>",
		str(_buffs.keys()),
	]
