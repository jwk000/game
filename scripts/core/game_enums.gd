extends Object
class_name GameEnums
##
## Global enums shared across all data Resources and runtime nodes.
##
## Why an Object class (not autoload): These are pure value types.
## We just need them in the global type cache so any script can reference
## them as `GameEnums.AttackType.NORMAL`. No instances are ever created.
##
## Reference: docs/03-units-races/README.md §3.1 (4×4 matrix), docs/06-combat-skills/

# ─── Race ────────────────────────────────────────────────────────────────────
enum Race {
	NEUTRAL = 0,    # Creeps, neutrals, environment
	HUMAN = 1,      # Iron Pact (M0/M1 MVP race)
	ORC = 2,        # Rageborn (v1.x post-launch)
	UNDEAD = 3,     # Blightshade (v1.x post-launch)
}

# ─── Faction ─────────────────────────────────────────────────────────────────
# Combat-time team alignment (independent of Race).
# A Human unit captured by AI could be Race=HUMAN but Faction=ENEMY.
enum Faction {
	NEUTRAL = 0,
	FRIENDLY = 1,
	ENEMY = 2,
}

# ─── Attack Type (4) ─────────────────────────────────────────────────────────
# Reference: 03-units-races §3.1.1 4×4 damage type matrix
enum AttackType {
	NORMAL = 0,      # Footmen, infantry
	PIERCING = 1,    # Archers, ranged kinetic
	MAGIC = 2,       # Sorceress, casters
	SIEGE = 3,       # Catapults, anti-building
}

# ─── Armor Type (4) ──────────────────────────────────────────────────────────
enum ArmorType {
	LIGHT = 0,       # Casters, archers
	MEDIUM = 1,      # Light infantry, archers
	HEAVY = 2,       # Knights, frontline
	FORTIFIED = 3,   # Buildings, siege weapons
}

# ─── Movement Type ───────────────────────────────────────────────────────────
enum MoveType {
	GROUND = 0,      # Walks. Blocked by terrain.
	FLYING = 1,      # Ignores terrain. Only ranged + flying can hit.
	NAVAL = 2,       # Reserved for v2 (sea race)
}

# ─── Unit Role ───────────────────────────────────────────────────────────────
# Used for AI target priority & UI grouping.
enum UnitRole {
	MAIN_MELEE = 0,         # 主战近战
	MAIN_RANGED = 1,        # 主战远程
	SUPPORT_HEAL = 2,       # 治疗
	SUPPORT_CASTER = 3,     # 法术
	ELITE_HEAVY = 4,        # 精英重型
	ELITE_FAST = 5,         # 精英突袭
	FLYER = 6,              # 飞行
	SIEGE = 7,              # 攻城
	SCOUT = 8,              # 侦察 (隐身刺客)
	HERO = 9,               # 英雄
	ULTIMATE = 10,          # 终极兵种 (圣骑士长/末日酋长/巫妖王)
}

# ─── Buff Category ───────────────────────────────────────────────────────────
# Reference: 06-combat-skills §6.4.1 Buff types
enum BuffCategory {
	HASTE = 0,           # 加速 - same-source no-stack, diff-source multiplicative
	SLOW = 1,            # 减速 - take max
	STUN = 2,            # 眩晕 - take max
	SILENCE = 3,         # 沉默 - take max
	AMPLIFY = 4,         # 受伤 +X% - additive cap +50%
	ARMOR_BREAK = 5,     # 减护甲 - cap -8
	DOT = 6,             # 持续伤害 - max 5 stacks
	HOT = 7,             # 持续治疗 - additive
	SHIELD = 8,          # 护盾 - take strongest
	INVULN = 9,          # 无敌 - take strongest
	STEALTH = 10,        # 隐身
	BUFF_GENERIC = 99,   # Anything else
}

# ─── Damage Source ───────────────────────────────────────────────────────────
# Where damage came from (for log, kill credit, threat calc).
enum DamageSource {
	UNKNOWN = 0,
	BASIC_ATTACK = 1,
	ABILITY = 2,
	BUFF_DOT = 3,
	ENVIRONMENT = 4,
	REFLECT = 5,
}

# ─── Targeting ───────────────────────────────────────────────────────────────
enum TargetType {
	SELF = 0,
	ALLY = 1,
	ALLY_INCLUDING_SELF = 2,
	ENEMY = 3,
	ANY_UNIT = 4,
	GROUND_POINT = 5,    # AOE on ground
	NO_TARGET = 6,       # Self-cast / passive
}

# ─── Building Tier ───────────────────────────────────────────────────────────
enum BuildingTier {
	T1 = 1,    # Barracks, basic
	T2 = 2,    # Sanctuary, advanced
	T3 = 3,    # Workshop, elite
}

# ─── M2 Building Stage ───────────────────────────────────────────────────────
# Runtime lifecycle of a single building instance.
enum BuildingStage {
	PLACEHOLDER = 0,   # Empty plot reserved on the grid (M2 not used yet)
	UNDER_CONSTRUCTION = 1,  # Being built or upgraded; not productive
	NORMAL = 2,        # Operational; producing/training/researching
	DAMAGED = 3,       # PvP-only (M2 placeholder, not used in v1.0)
}

# ─── M2 Upkeep Tier ──────────────────────────────────────────────────────────
# Food pressure tiers per Warcraft 3 model.
# Thresholds match docs/02-base-camp/README.md §2.4.
enum UpkeepTier {
	NONE = 0,      # population <= 50 of cap → 100% gold income
	LOW = 1,       # population in (50, 80] of cap → 75% gold income (-25%)
	HIGH = 2,      # population > 80 of cap → 50% gold income (-50%)
}

# ─── M2 Queue Type ───────────────────────────────────────────────────────────
# Identifier for which queue is being referenced (slot unlocks, UI, save).
enum QueueType {
	CONSTRUCTION = 0,  # Build/upgrade queue (1→3 slots, unlocks via Hold)
	TRAINING = 1,      # Per-barracks training queue (capacity = barracks_lvl * 2)
	RESEARCH = 2,      # Lab research queue (1 slot in M2)
}

# ─── Terrain Type ────────────────────────────────────────────────────────────
# Reference: docs/05-field-map/README.md §5.1
# Determines movement speed multiplier and walkability per move_type.
enum TerrainType {
	GRASS = 0,         # 100% speed, walkable, baseline
	FOREST = 1,        # 80% speed, walkable, blocks LOS
	HILL = 2,          # 60% speed, walkable, archers gain +1 range
	SWAMP = 3,         # 70% speed, walkable, ground only
	WATER = 4,         # impassable for ground, flying ignores
	MOUNTAIN = 5,      # impassable for ground, flying ignores
	ROAD = 6,          # 130% speed bonus, walkable
	BUILDING = 7,      # impassable, flying ignores (occupied by buildings)
}

# Speed multipliers for ground units. Flying units always = 1.0 unless WATER/MOUNTAIN.
# Stored as Dictionary[TerrainType, float] (Godot can't have const array of floats indexed by enum).
const TERRAIN_SPEED_MULTIPLIER: Dictionary = {
	TerrainType.GRASS:    1.00,
	TerrainType.FOREST:   0.80,
	TerrainType.HILL:     0.60,
	TerrainType.SWAMP:    0.70,
	TerrainType.WATER:    0.00,   # impassable
	TerrainType.MOUNTAIN: 0.00,   # impassable
	TerrainType.ROAD:     1.30,
	TerrainType.BUILDING: 0.00,   # impassable
}


# ─── Helper: damage multiplier table ────────────────────────────────────────
# Static lookup for AttackType × ArmorType (4×4).
# Reference: 03-units-races §3.1.1
const DAMAGE_MULTIPLIER := {
	AttackType.NORMAL: {
		ArmorType.LIGHT: 1.00,
		ArmorType.MEDIUM: 1.50,
		ArmorType.HEAVY: 0.80,
		ArmorType.FORTIFIED: 0.70,
	},
	AttackType.PIERCING: {
		ArmorType.LIGHT: 2.00,
		ArmorType.MEDIUM: 0.75,
		ArmorType.HEAVY: 1.00,
		ArmorType.FORTIFIED: 0.35,
	},
	AttackType.MAGIC: {
		ArmorType.LIGHT: 1.25,
		ArmorType.MEDIUM: 0.75,
		ArmorType.HEAVY: 2.00,
		ArmorType.FORTIFIED: 0.35,
	},
	AttackType.SIEGE: {
		ArmorType.LIGHT: 1.00,
		ArmorType.MEDIUM: 0.50,
		ArmorType.HEAVY: 1.00,
		ArmorType.FORTIFIED: 1.50,
	},
}


## Get the damage multiplier for an attack vs armor combination.
## Returns 1.0 if the combination is invalid (defensive default).
static func get_damage_multiplier(attack: AttackType, armor: ArmorType) -> float:
	if not DAMAGE_MULTIPLIER.has(attack):
		push_warning("[GameEnums] Unknown attack type: %s" % attack)
		return 1.0
	var armor_table: Dictionary = DAMAGE_MULTIPLIER[attack]
	if not armor_table.has(armor):
		push_warning("[GameEnums] Unknown armor type: %s vs attack %s" % [armor, attack])
		return 1.0
	return armor_table[armor]


## Compute damage reduction from armor value.
## Formula (from 03-units-races §3.1.4):  reduction = (A * 0.06) / (1 + 0.06 * A)
## Examples:
##   armor=0  -> 0%
##   armor=5  -> 23.1%
##   armor=10 -> 37.5%
##   armor=15 -> 47.4%
##   (armor cap is 15 in this game)
static func get_armor_reduction(armor_value: int) -> float:
	if armor_value <= 0:
		return 0.0
	var a: float = float(armor_value)
	return (a * 0.06) / (1.0 + 0.06 * a)


# ─── Terrain Helpers ─────────────────────────────────────────────────────────

## Speed multiplier for `terrain` and given `move_type`.
## Flying units ignore most terrain (always 1.0) but still can't go over WATER/MOUNTAIN walls.
## Actually flying CAN go over water/mountain — those are only "impassable" for ground.
## Building tiles block flying too (stacked occupancy).
##
## Returns 0.0 if the unit cannot enter that terrain (impassable).
static func get_terrain_speed(terrain: TerrainType, move_type: MoveType) -> float:
	# Flying units bypass all ground-only restrictions except buildings.
	if move_type == MoveType.FLYING:
		if terrain == TerrainType.BUILDING:
			return 0.0
		return 1.0
	# Ground / Naval: use the table.
	if not TERRAIN_SPEED_MULTIPLIER.has(terrain):
		push_warning("[GameEnums] Unknown terrain type: %s" % terrain)
		return 1.0
	return TERRAIN_SPEED_MULTIPLIER[terrain]


## Is `terrain` walkable for a unit with `move_type`?
static func is_terrain_walkable(terrain: TerrainType, move_type: MoveType) -> bool:
	return get_terrain_speed(terrain, move_type) > 0.0
