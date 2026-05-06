@tool
extends Resource
class_name BuildingData
##
## BuildingData - Static definition for one building type.
##
## .tres files in: resources/buildings/{race}/{building_id}.tres
##
## Reference: docs/02-base-camp/README.md §2.3 building lists

# ─── Identity ────────────────────────────────────────────────────────────────
@export_group("Identity")
@export var building_id: StringName = &""
@export var display_name: String = "Unnamed Building"
@export_multiline var description: String = ""
@export var race: GameEnums.Race = GameEnums.Race.NEUTRAL
@export var icon: Texture2D = null

## High-level category for UI grouping & build menu sections.
enum Category {
	HOLD = 0,           # 城堡核心
	BARRACKS = 1,       # 训练兵种
	RESOURCE = 2,       # 金矿/伐木场
	FARM = 3,           # 人口
	WORKSHOP = 4,       # 攻城/特殊
	SHRINE = 5,         # 魔法圣所/英雄祭坛
	UTILITY = 6,        # 仓库/商店/铁匠铺
	DEFENSE = 7,        # 箭塔
}
@export var category: Category = Category.UTILITY

# ─── Tier & Hold Requirements ────────────────────────────────────────────────
@export_group("Requirements")
## What Hold (城堡) level is required to construct/upgrade to this level.
@export_range(1, 8, 1) var requires_hold_level: int = 1
## Other buildings that must exist before this one can be built.
@export var prerequisites: Array[Resource] = []  # Array[BuildingData]

# ─── Vitals ──────────────────────────────────────────────────────────────────
@export_group("Vitals")
@export_range(100, 5000, 50) var max_hp: int = 500
@export var armor_type: GameEnums.ArmorType = GameEnums.ArmorType.FORTIFIED
@export_range(0, 30, 1) var armor_value: int = 5
@export_range(1, 4, 1) var grid_size: int = 1   # Footprint in grid cells

# ─── Construction Cost (per upgrade level) ───────────────────────────────────
@export_group("Construction (per-level)")
## Gold cost to upgrade to level N. Index 0 = build (level 1), index 1 = upgrade to L2, etc.
@export var cost_gold_per_level: PackedInt32Array = PackedInt32Array([100])
@export var cost_wood_per_level: PackedInt32Array = PackedInt32Array([50])
## Build/upgrade duration in seconds.
@export var build_time_sec_per_level: PackedFloat32Array = PackedFloat32Array([60.0])
## Max upgradeable level (1 = single level, no upgrades).
@export_range(1, 8, 1) var max_level: int = 1

# ─── Production / Capacity ───────────────────────────────────────────────────
@export_group("Production")
## Units this building can train (only for BARRACKS/WORKSHOP/etc).
@export var trainable_units: Array[Resource] = []  # Array[UnitData]
## Population this building provides (FARM only). 0 if N/A.
@export var population_provided_per_level: PackedInt32Array = PackedInt32Array([0])
## Resource production per minute (RESOURCE buildings).
## Indices: [0]=gold/min, [1]=wood/min. Per-level array.
@export var gold_per_minute_per_level: PackedFloat32Array = PackedFloat32Array([0.0])
@export var wood_per_minute_per_level: PackedFloat32Array = PackedFloat32Array([0.0])
## Storage capacity for resources (warehouses/halls). Per-level.
@export var storage_capacity_gold_per_level: PackedInt32Array = PackedInt32Array([0])
@export var storage_capacity_wood_per_level: PackedInt32Array = PackedInt32Array([0])

# ─── Combat (defense towers) ─────────────────────────────────────────────────
@export_group("Combat (defense)")
@export var can_attack: bool = false
@export_range(0, 200, 1) var attack_damage: int = 0
@export_range(0, 12, 1) var attack_range: int = 0
@export var attack_type: GameEnums.AttackType = GameEnums.AttackType.NORMAL
@export_range(0.5, 5.0, 0.1) var attack_interval: float = 1.5

# ─── Visual / Audio ──────────────────────────────────────────────────────────
@export_group("Visual & Audio")
@export var sprite_per_level: Array[Texture2D] = []
@export_file("*.tscn") var construction_vfx_scene: String = ""
@export_file("*.ogg") var sfx_construction_complete: String = ""


# ─── Helpers ─────────────────────────────────────────────────────────────────

func get_cost_gold_at(level: int) -> int:
	return _get_packed_int(cost_gold_per_level, level)


func get_cost_wood_at(level: int) -> int:
	return _get_packed_int(cost_wood_per_level, level)


func get_build_time_at(level: int) -> float:
	return _get_packed_float(build_time_sec_per_level, level)


func get_population_at(level: int) -> int:
	return _get_packed_int(population_provided_per_level, level)


func get_gold_per_minute_at(level: int) -> float:
	return _get_packed_float(gold_per_minute_per_level, level)


func get_wood_per_minute_at(level: int) -> float:
	return _get_packed_float(wood_per_minute_per_level, level)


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
	if building_id == &"":
		errs.append("building_id is empty")
	if max_level < 1:
		errs.append("max_level must be >= 1")
	if cost_gold_per_level.size() < max_level:
		errs.append("cost_gold_per_level needs %d entries, has %d" % [max_level, cost_gold_per_level.size()])
	return errs


func _to_string() -> String:
	return "[BuildingData id=%s cat=%s lvl_max=%d]" % [
		building_id, Category.keys()[category], max_level,
	]
