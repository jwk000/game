@tool
extends Resource
class_name AbilityData
##
## AbilityData - Static definition for an ability/skill.
## Used by both unit special skills (e.g. Sorceress Slow) and hero skills (Q/W/E/R).
##
## .tres files in: resources/abilities/{race}/{ability_id}.tres
##
## Reference: docs/06-combat-skills/README.md §6.3 ability framework

# ─── Identity ────────────────────────────────────────────────────────────────
@export_group("Identity")
@export var ability_id: StringName = &""
@export var display_name: String = "Unnamed Ability"
@export_multiline var description: String = ""
@export var icon: Texture2D = null

# ─── Slot ────────────────────────────────────────────────────────────────────
## Hero ability slot. UNIT_SPECIAL = belongs to a unit, not a hero.
enum AbilitySlot {
	UNIT_SPECIAL = 0,
	HERO_Q = 1,
	HERO_W = 2,
	HERO_E = 3,
	HERO_R = 4,  # Ultimate, hero level 6 unlock
}
@export var slot: AbilitySlot = AbilitySlot.UNIT_SPECIAL

# ─── Levels ──────────────────────────────────────────────────────────────────
@export_group("Levels")
## Max upgradable level for this ability. 1 = single level (passive). 3 = Q/W/E. 1 = R.
@export_range(1, 5, 1) var max_level: int = 3
## Hero level required to first allocate this ability (R=6, others=1).
@export_range(1, 10, 1) var unlock_at_hero_level: int = 1

# ─── Cost & Cooldown (per-level arrays) ──────────────────────────────────────
@export_group("Cost & Cooldown")
## MP cost. Index = level-1. e.g. [60, 75, 90] for L1/L2/L3.
@export var mp_cost: PackedInt32Array = PackedInt32Array([0])
## Cooldown in seconds. Index = level-1.
@export var cooldown_sec: PackedFloat32Array = PackedFloat32Array([10.0])
## Cast range in tiles. 0 = self-cast.
@export_range(0, 20, 1) var cast_range: int = 0

# ─── Targeting ───────────────────────────────────────────────────────────────
@export_group("Targeting")
@export var target_type: GameEnums.TargetType = GameEnums.TargetType.NO_TARGET
## AOE radius in tiles. 0 = single target.
@export_range(0.0, 10.0, 0.5) var aoe_radius: float = 0.0
## Cast time before effect triggers (seconds). 0 = instant.
@export_range(0.0, 5.0, 0.1) var cast_time: float = 0.0

# ─── Effect Numbers (per-level arrays) ───────────────────────────────────────
@export_group("Effect Values (per-level)")
## Primary numeric effect (damage / heal / buff strength). Index = level-1.
## E.g. Holy Light heal: [100, 200, 300].
@export var primary_value: PackedFloat32Array = PackedFloat32Array([0.0])
## Secondary value: stun duration / slow %, etc. Index = level-1.
@export var secondary_value: PackedFloat32Array = PackedFloat32Array([0.0])
## Effect duration in seconds. Index = level-1.
@export var duration_sec: PackedFloat32Array = PackedFloat32Array([0.0])

# ─── Buffs Applied ───────────────────────────────────────────────────────────
## BuffData resources to apply on hit/cast.
@export var applies_buffs: Array[Resource] = []  # Array[BuffData]

# ─── Behavior Flags ──────────────────────────────────────────────────────────
@export_group("Flags")
@export var is_passive: bool = false
@export var is_aura: bool = false
@export var aura_radius: float = 0.0
## Can the unit move while casting? (False = stops in place to channel.)
@export var move_while_casting: bool = true
## Bypass magic immunity / silence?
@export var ignores_magic_immune: bool = false

# ─── Visual / Audio ──────────────────────────────────────────────────────────
@export_group("Visual & Audio")
@export_file("*.tscn") var cast_vfx_scene: String = ""
@export_file("*.tscn") var hit_vfx_scene: String = ""
@export_file("*.ogg") var sfx_cast_path: String = ""


# ─── Computed Helpers ────────────────────────────────────────────────────────

## Get the MP cost at a given level (1-indexed). Returns last value if level
## exceeds the array (defensive: don't crash on bad data).
func get_mp_cost_at(level: int) -> int:
	return _get_packed_int(mp_cost, level)


func get_cooldown_at(level: int) -> float:
	return _get_packed_float(cooldown_sec, level)


func get_primary_value_at(level: int) -> float:
	return _get_packed_float(primary_value, level)


func get_secondary_value_at(level: int) -> float:
	return _get_packed_float(secondary_value, level)


func get_duration_at(level: int) -> float:
	return _get_packed_float(duration_sec, level)


func _get_packed_int(arr: PackedInt32Array, level: int) -> int:
	if arr.is_empty():
		return 0
	var idx: int = clampi(level - 1, 0, arr.size() - 1)
	return arr[idx]


func _get_packed_float(arr: PackedFloat32Array, level: int) -> float:
	if arr.is_empty():
		return 0.0
	var idx: int = clampi(level - 1, 0, arr.size() - 1)
	return arr[idx]


func validate() -> Array[String]:
	var errs: Array[String] = []
	if ability_id == &"":
		errs.append("ability_id is empty")
	if max_level < 1:
		errs.append("max_level must be >= 1")
	if mp_cost.size() < max_level:
		errs.append("mp_cost array size %d < max_level %d" % [mp_cost.size(), max_level])
	if cooldown_sec.size() < max_level:
		errs.append("cooldown_sec array size %d < max_level %d" % [cooldown_sec.size(), max_level])
	return errs


func _to_string() -> String:
	return "[AbilityData id=%s slot=%s lvl_max=%d]" % [
		ability_id, AbilitySlot.keys()[slot], max_level,
	]
