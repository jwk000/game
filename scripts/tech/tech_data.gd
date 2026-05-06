@tool
extends Resource
class_name TechData
##
## TechData - Static definition for a tech-tree research entry.
##
## .tres files in: resources/tech/{race}/{tech_id}.tres
##
## Reference: docs/04-tech-tree/README.md

@export_group("Identity")
@export var tech_id: StringName = &""
@export var display_name: String = "Unnamed Tech"
@export_multiline var description: String = ""
@export var race: GameEnums.Race = GameEnums.Race.NEUTRAL
@export var icon: Texture2D = null

@export_group("Requirements")
## Hold (城堡) level required.
@export_range(1, 8, 1) var requires_hold_level: int = 1
## Other techs that must be researched first.
@export var prerequisite_techs: Array[Resource] = []  # Array[TechData]
## Building required to research this (e.g. Research Lab).
@export var researched_at: StringName = &""

@export_group("Levels")
## Max upgradable level (e.g. armor upgrades L1/L2/L3).
@export_range(1, 5, 1) var max_level: int = 1

@export_group("Cost (per-level)")
@export var cost_gold_per_level: PackedInt32Array = PackedInt32Array([100])
@export var cost_wood_per_level: PackedInt32Array = PackedInt32Array([50])
@export var research_time_sec_per_level: PackedFloat32Array = PackedFloat32Array([60.0])

@export_group("Effects")
## Free-form effect descriptors. Runtime tech_manager interprets these.
## Format: {"type": "unit_damage_bonus", "target_role": "MAIN_MELEE", "value": 0.10}
## Index = level-1.
@export var effects_per_level: Array[Dictionary] = []


# ─── Helpers ─────────────────────────────────────────────────────────────────

func get_cost_gold_at(level: int) -> int:
	if cost_gold_per_level.is_empty():
		return 0
	var idx: int = clampi(level - 1, 0, cost_gold_per_level.size() - 1)
	return cost_gold_per_level[idx]


func get_cost_wood_at(level: int) -> int:
	if cost_wood_per_level.is_empty():
		return 0
	var idx: int = clampi(level - 1, 0, cost_wood_per_level.size() - 1)
	return cost_wood_per_level[idx]


func get_research_time_at(level: int) -> float:
	if research_time_sec_per_level.is_empty():
		return 0.0
	var idx: int = clampi(level - 1, 0, research_time_sec_per_level.size() - 1)
	return research_time_sec_per_level[idx]


func get_effects_at(level: int) -> Dictionary:
	if effects_per_level.is_empty():
		return {}
	var idx: int = clampi(level - 1, 0, effects_per_level.size() - 1)
	return effects_per_level[idx]


func validate() -> Array[String]:
	var errs: Array[String] = []
	if tech_id == &"":
		errs.append("tech_id is empty")
	if max_level < 1:
		errs.append("max_level must be >= 1")
	return errs


func _to_string() -> String:
	return "[TechData id=%s lvl_max=%d]" % [tech_id, max_level]
