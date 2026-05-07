@tool
extends Resource
class_name UnitData
##
## UnitData - Static data definition for one unit type.
##
## Design: Pure data Resource. NO runtime state (no current_hp, no position).
## Runtime state lives in UnitBase (T013). UnitData is the mold; UnitBase is the cast unit.
##
## .tres files live in: resources/units/{race}/{unit_id}.tres
## Example: resources/units/human/h1_squire.tres
##
## Reference: docs/03-units-races/README.md §3.2 unit attribute structure

# ─── Identity ────────────────────────────────────────────────────────────────
@export_group("Identity")
## Stable unique ID, e.g. "h1_squire", "o1_grunt", "u1_ghoul". Used for save/load
## refs and translation keys (i18n: "unit.h1_squire.name").
@export var unit_id: StringName = &""
## Display name fallback. Real localization goes through tr("unit.%s.name" % unit_id).
@export var display_name: String = "Unnamed Unit"
@export var race: GameEnums.Race = GameEnums.Race.NEUTRAL
@export var role: GameEnums.UnitRole = GameEnums.UnitRole.MAIN_MELEE
## Short flavor description (English fallback; localize via i18n).
@export_multiline var description: String = ""

# ─── Stats: Vitals ───────────────────────────────────────────────────────────
@export_group("Vitals")
## Base HP at level 1 / no upgrades. Range typically 80-800.
@export_range(1, 2000, 1) var max_hp: int = 100
## Mana pool for ability casters. 0 = unit has no mana.
@export_range(0, 500, 1) var max_mp: int = 0
## MP regen per second when out of combat (and in for casters). 0 = none.
@export_range(0.0, 10.0, 0.1) var mp_regen_per_sec: float = 0.0

# ─── Stats: Combat ───────────────────────────────────────────────────────────
@export_group("Combat")
## Base damage per attack (before armor reduction or attack-vs-armor multiplier).
## A "DPS" of 12 with attack_speed=1.5s means base_damage ≈ 18.
@export_range(0, 500, 1) var base_damage: int = 10
## Damage variance: actual damage = base ± (base * variance). 0.10 = ±10%.
@export_range(0.0, 0.5, 0.01) var damage_variance: float = 0.10
## Seconds between attacks. 1.0 = 1 attack/sec. Lower = faster.
@export_range(0.1, 5.0, 0.1) var attack_interval: float = 1.5
## How far away the unit can attack (in tiles/cells). 1 = melee, 4-8 = ranged.
@export_range(1, 12, 1) var attack_range: int = 1
@export var attack_type: GameEnums.AttackType = GameEnums.AttackType.NORMAL
@export var armor_type: GameEnums.ArmorType = GameEnums.ArmorType.MEDIUM
## Armor value 0-15 (cap from GDD §3.1.4). Use Buffs to break armor below 0.
@export_range(0, 15, 1) var armor_value: int = 0
## Splash radius for AoE attacks (e.g. catapult). 0 = single target.
@export_range(0.0, 5.0, 0.5) var splash_radius: float = 0.0

# ─── Stats: Movement ─────────────────────────────────────────────────────────
@export_group("Movement")
@export var move_type: GameEnums.MoveType = GameEnums.MoveType.GROUND
## GDD speed brackets: slow=200 / normal=270 / fast=320 / very fast=400.
## Stored as integer for save-determinism.
@export_range(0, 600, 10) var move_speed: int = 270
## How quickly the unit can change facing. degrees/sec. 0 = instant snap.
@export_range(0.0, 720.0, 30.0) var turn_rate: float = 360.0
## Collision/footprint radius in pixels. Visual & pathfinding hint.
@export_range(8.0, 64.0, 1.0) var collision_radius: float = 16.0

# ─── Stats: Vision ───────────────────────────────────────────────────────────
@export_group("Vision")
## Sight range in tiles. Used for fog of war & target acquisition.
@export_range(1, 12, 1) var sight_range: int = 5
## Can this unit see invisible/stealthed units? (e.g. detector buildings)
@export var can_detect_invisible: bool = false

# ─── Economy ─────────────────────────────────────────────────────────────────
@export_group("Economy")
## Gold cost to train.
@export_range(0, 1000, 5) var cost_gold: int = 60
## Wood cost to train.
@export_range(0, 500, 5) var cost_wood: int = 15
## Food/population cost. Range 1-7 per GDD.
@export_range(1, 7, 1) var population_cost: int = 2
## Build/training time in seconds.
@export_range(1.0, 120.0, 1.0) var build_time_sec: float = 20.0
## Building/structure that can train this unit (StringName ref to BuildingData.id).
@export var trained_at: StringName = &""

# ─── Abilities & Tags ────────────────────────────────────────────────────────
@export_group("Abilities & Tags")
## List of AbilityData resources (special skills, e.g. Sorceress slow).
## Mostly empty for grunt-tier units.
@export var abilities: Array[Resource] = []  # Array[AbilityData] - typed at runtime
## Free-form tags for AI/Buff filtering (e.g. ["humanoid", "magic_immune", "summon"]).
@export var tags: PackedStringArray = PackedStringArray()
## Is this unit a hero? Heroes have levels, exp, items, special revive flow.
@export var is_hero: bool = false
## Is this a summoned unit? Summons don't cost population, leave no corpse.
@export var is_summoned: bool = false

# ─── Visual / Audio Hooks ────────────────────────────────────────────────────
@export_group("Visual & Audio")
## Sprite sheet for idle/walk/attack/die animations. Optional in M0.
@export var sprite_frames: SpriteFrames = null
## Icon for HUD/portrait. 64×64 PNG recommended.
@export var icon: Texture2D = null
## Sound effect on attack swing (path to .ogg in audio/sfx/units/).
@export_file("*.ogg") var sfx_attack_path: String = ""
## Sound effect on death.
@export_file("*.ogg") var sfx_death_path: String = ""
## v0.0.8: Sound effect when this unit is hit (received damage).
## When empty, runtime falls back to audio/sfx/units/_shared/melee_hit.ogg
## (or the appropriate shared sfx by attack type).
@export_file("*.ogg") var sfx_hit_path: String = ""
## v0.0.8: Sound effect for one footstep. Triggered on walk-cycle frame 0
## and frame 3 (~half-cycle apart) so a 6-frame walk @10 fps emits ~3 footsteps
## per second per unit. Falls back to audio/sfx/units/_shared/footstep_*.ogg.
@export_file("*.ogg") var sfx_footstep_path: String = ""


# ─── Computed Helpers ────────────────────────────────────────────────────────

## Derived DPS = base_damage / attack_interval. Used for UI tooltips & balancing.
func get_dps() -> float:
	if attack_interval <= 0.0:
		return 0.0
	return float(base_damage) / attack_interval


## Roll one attack's damage (with variance). Returns int (Godot RNG-bound).
## Caller is responsible for armor & damage-type math (see compute_damage_to).
func roll_attack_damage() -> int:
	var roll: float = randf_range(1.0 - damage_variance, 1.0 + damage_variance)
	return int(round(float(base_damage) * roll))


## Compute the actual damage this unit would deal to a target with given
## armor type and armor value. Includes both type matrix AND flat armor reduction.
##
## Formula:
##   raw = roll_attack_damage()
##   typed = raw * DAMAGE_MULTIPLIER[attack_type][target_armor_type]
##   final = typed * (1 - armor_reduction(target_armor_value))
func compute_damage_to(
	target_armor_type: GameEnums.ArmorType,
	target_armor_value: int,
) -> int:
	var raw: int = roll_attack_damage()
	var type_mult: float = GameEnums.get_damage_multiplier(attack_type, target_armor_type)
	var armor_red: float = GameEnums.get_armor_reduction(target_armor_value)
	var final: float = float(raw) * type_mult * (1.0 - armor_red)
	# Damage floor: any successful hit deals at least 1.
	return max(1, int(round(final)))


## Validation hook (called by tests + editor `_get_property_list` warnings).
## Returns array of error strings; empty array = data is valid.
func validate() -> Array[String]:
	var errs: Array[String] = []
	if unit_id == &"":
		errs.append("unit_id is empty")
	if max_hp <= 0:
		errs.append("max_hp must be > 0")
	if base_damage < 0:
		errs.append("base_damage must be >= 0")
	if attack_interval <= 0.0:
		errs.append("attack_interval must be > 0")
	if armor_value > 15:
		errs.append("armor_value %d exceeds GDD cap of 15" % armor_value)
	if population_cost < 1 or population_cost > 7:
		errs.append("population_cost %d outside GDD range 1-7" % population_cost)
	return errs


func _to_string() -> String:
	return "[UnitData id=%s race=%s hp=%d dps=%.1f]" % [
		unit_id, GameEnums.Race.keys()[race], max_hp, get_dps(),
	]
