@tool
extends Resource
class_name BuffData
##
## BuffData - Static definition for a buff/debuff/status effect.
##
## Runtime instances live as BuffInstance nodes attached to UnitBase.
## BuffData is the cookie-cutter; BuffInstance is one cookie.
##
## .tres files in: resources/buffs/{buff_id}.tres
##
## Reference: docs/06-combat-skills/README.md §6.4 Buff system
##   - Same source: refresh duration (no stack)
##   - Diff source numeric: additive, capped
##   - Diff source multiplier: multiplicative
##   - Control (stun/silence): take longest
##   - DOT: stack up to 5

# ─── Identity ────────────────────────────────────────────────────────────────
@export_group("Identity")
@export var buff_id: StringName = &""
@export var display_name: String = "Unnamed Buff"
@export_multiline var description: String = ""
@export var icon: Texture2D = null
@export var category: GameEnums.BuffCategory = GameEnums.BuffCategory.BUFF_GENERIC

# ─── Duration & Stacking ─────────────────────────────────────────────────────
@export_group("Duration & Stacking")
## Duration in seconds. -1 = permanent until manually removed (e.g. aura buffs).
@export var duration_sec: float = 5.0
## How often the buff "ticks" (for DOT/HOT). 0 = no tick (one-shot or aura).
@export var tick_interval_sec: float = 1.0
## Max stacks from different sources. 1 = no stacking, only refresh.
@export_range(1, 10, 1) var max_stacks: int = 1

## Stack rule for same-source re-application.
enum SameSourceRule {
	REFRESH = 0,        # Same buff, same caster: reset duration. (default for most)
	IGNORE = 1,         # New cast does nothing; first one stays.
	REPLACE = 2,        # New cast replaces the old (use for level-up scenarios).
}
@export var same_source_rule: SameSourceRule = SameSourceRule.REFRESH

## Stack rule for different-source re-application.
enum DiffSourceRule {
	STACK_ADDITIVE = 0,    # Numeric add: +5 armor + +5 armor = +10
	STACK_MULTIPLICATIVE = 1,  # Multipliers: (1+0.3)*(1+0.3) = 1.69
	TAKE_MAX = 2,           # Strongest only (slow, stun, shield)
	STACK_INSTANCES = 3,    # Each application = separate countdown (DOT max 5)
}
@export var diff_source_rule: DiffSourceRule = DiffSourceRule.TAKE_MAX

# ─── Effect Magnitude ────────────────────────────────────────────────────────
@export_group("Effects")
## Primary effect value: damage/sec for DOT, heal/sec for HOT, +X% for haste, etc.
@export var primary_value: float = 0.0
## Secondary value: e.g. armor change, attack speed change, move speed multiplier.
@export var secondary_value: float = 0.0
## Cap on additive stacking (e.g. armor break cap -8, amplify cap +50%).
@export var stack_cap: float = -1.0  # -1 = no cap

# ─── Stat Modifiers ──────────────────────────────────────────────────────────
@export_group("Stat Modifiers")
@export var move_speed_multiplier: float = 1.0   # 1.0 = no change, 0.6 = 40% slow
@export var attack_speed_multiplier: float = 1.0
@export var damage_dealt_multiplier: float = 1.0  # 1.5 = +50% damage
@export var damage_taken_multiplier: float = 1.0  # 1.2 = +20% taken (amplify)
@export var armor_modifier: int = 0               # +/- flat armor
@export var hp_regen_per_sec: float = 0.0         # +/- HP per second

# ─── Control Flags ───────────────────────────────────────────────────────────
@export_group("Control Effects")
@export var stuns: bool = false
@export var silences: bool = false
@export var roots: bool = false           # Cannot move but can attack
@export var disarms: bool = false         # Cannot attack but can move
@export var grants_invuln: bool = false   # Immune to all damage
@export var grants_magic_immune: bool = false
@export var grants_stealth: bool = false

# ─── Dispel Properties ───────────────────────────────────────────────────────
@export_group("Dispel")
## Can this buff be dispelled by a generic dispel ability?
@export var is_dispellable: bool = true
## Is this a "buff" (good) or "debuff" (bad)? Affects targeted dispel behavior.
@export var is_debuff: bool = false

# ─── Visual / Audio ──────────────────────────────────────────────────────────
@export_group("Visual & Audio")
@export_file("*.tscn") var fx_scene: String = ""  # Particles attached to unit
@export_file("*.ogg") var sfx_apply_path: String = ""


# ─── Helpers ─────────────────────────────────────────────────────────────────

## Total ticks this buff will fire over its duration.
## Returns 0 if non-ticking or permanent.
func get_total_ticks() -> int:
	if tick_interval_sec <= 0.0 or duration_sec < 0.0:
		return 0
	return int(floor(duration_sec / tick_interval_sec))


func is_permanent() -> bool:
	return duration_sec < 0.0


func validate() -> Array[String]:
	var errs: Array[String] = []
	if buff_id == &"":
		errs.append("buff_id is empty")
	if max_stacks < 1:
		errs.append("max_stacks must be >= 1")
	return errs


func _to_string() -> String:
	# BuffCategory has non-contiguous values (BUFF_GENERIC = 99), so .keys()[category]
	# crashes. Use find_key for a robust label lookup.
	var cat_name: String = "?"
	var cat_keys: Array = GameEnums.BuffCategory.keys()
	for k in cat_keys:
		if GameEnums.BuffCategory[k] == category:
			cat_name = String(k)
			break
	return "[BuffData id=%s cat=%s dur=%.1fs]" % [buff_id, cat_name, duration_sec]
