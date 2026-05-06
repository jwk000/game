extends RefCounted
class_name AbilityRegistry
##
## AbilityRegistry - Per-unit collection of AbilityInstance.
##
## One registry per unit. Holds 0..N abilities (e.g. Field Priest has 1,
## Crusader Captain has 1, hero units have 4). Drives cooldown ticking and
## provides try_cast lookup by ability_id.
##
## Owned by UnitBase. Not a Node — purely a data structure.
##
## Reference:
##   - docs/06-combat-skills/README.md §6.3 (Ability framework)
##   - scripts/abilities/ability_instance.gd
##

# id (StringName) → AbilityInstance
var _abilities: Dictionary = {}

# Owner unit (for binding new instances).
var owner_unit: Node = null


# ─── Construction ────────────────────────────────────────────────────────────

func _init(p_owner: Node = null) -> void:
	owner_unit = p_owner


# ─── Population ──────────────────────────────────────────────────────────────

## Add an ability to this registry. Returns the created AbilityInstance.
## If an instance with the same ability_id already exists, REPLACES it.
func add_ability(p_data: AbilityData, p_level: int = 1) -> AbilityInstance:
	if p_data == null:
		push_error("[AbilityRegistry] add_ability: p_data is null")
		return null
	if p_data.ability_id == &"":
		push_error("[AbilityRegistry] add_ability: ability_id is empty on %s" % str(p_data))
		return null
	var instance := AbilityInstance.new(p_data, owner_unit, p_level)
	_abilities[p_data.ability_id] = instance
	return instance


## Remove an ability by id. Returns true if removed, false if not found.
func remove_ability(ability_id: StringName) -> bool:
	if _abilities.has(ability_id):
		_abilities.erase(ability_id)
		return true
	return false


## Bulk-load all abilities from a UnitData's abilities[] array.
## Each entry is expected to be an AbilityData Resource.
## Skips null entries and entries with empty ability_id (logs a warning).
func load_from_unit_data(unit_data: Resource) -> int:
	if unit_data == null or not ("abilities" in unit_data):
		return 0
	var loaded: int = 0
	for entry in unit_data.abilities:
		if entry == null:
			continue
		if not (entry is AbilityData):
			push_warning("[AbilityRegistry] non-AbilityData entry in abilities[]: %s" % str(entry))
			continue
		if add_ability(entry as AbilityData) != null:
			loaded += 1
	return loaded


# ─── Queries ─────────────────────────────────────────────────────────────────

func has_ability(ability_id: StringName) -> bool:
	return _abilities.has(ability_id)


func get_ability(ability_id: StringName) -> AbilityInstance:
	return _abilities.get(ability_id, null)


func is_ready(ability_id: StringName) -> bool:
	var inst := get_ability(ability_id)
	if inst == null:
		return false
	return inst.is_ready()


func get_all_abilities() -> Array:
	return _abilities.values()


func get_ability_ids() -> Array:
	return _abilities.keys()


func size() -> int:
	return _abilities.size()


# ─── Casting ─────────────────────────────────────────────────────────────────

## Convenience: lookup ability by id and try to cast it.
## Returns CastResult enum (see AbilityInstance.CastResult).
##
## If ability_id doesn't exist, returns FAILED_NULL_DATA (the not-found case
## is treated as "configuration error" — same as having a null AbilityData).
func try_cast(ability_id: StringName, target: Variant = null) -> int:
	var inst := get_ability(ability_id)
	if inst == null:
		return AbilityInstance.CastResult.FAILED_NULL_DATA
	return inst.try_cast(target)


# ─── Tick ────────────────────────────────────────────────────────────────────

## Decrement all cooldowns. UnitBase calls this from _physics_process scaled by
## TimeManager.scaled_delta (so pause/2x speed work correctly).
func tick(delta: float) -> void:
	for inst in _abilities.values():
		(inst as AbilityInstance).tick(delta)


# ─── Debug ───────────────────────────────────────────────────────────────────

func _to_string() -> String:
	return "[AbilityRegistry size=%d ids=%s]" % [_abilities.size(), str(_abilities.keys())]
