extends Node
##
## Global Game State (Autoload singleton).
##
## Holds the player's persistent campaign state across scene transitions.
## All read/write goes through this singleton; modules should never store
## game state in their own private variables (use this as single source of truth).
##
## Saved by SaveManager periodically and on critical events.

# ─── Player Identity ─────────────────────────────────────────────────────────
var player_name: String = "Commander"
var current_race: String = "human"  # "human" / "orc" / "undead" - v1.0 only "human"
var play_session_id: String = ""

# ─── Resources (current values; capacities computed from buildings) ──────────
var resources: Dictionary = {
	"gold": 500,
	"wood": 300,
	"food": 100,
	"mana_crystal": 0,
	"special": 0,
}

# ─── Buildings (built so far in main base) ───────────────────────────────────
# Format: { "barracks": {"stage": 2, "construction_progress": 1.0}, ... }
var buildings: Dictionary = {}

# ─── Researched Tech ─────────────────────────────────────────────────────────
var researched_tech: Array[String] = []
var tech_in_progress: Dictionary = {}  # { "tech_id": progress_0_to_1 }

# ─── Heroes ──────────────────────────────────────────────────────────────────
# Format: { "paladin": {"level": 5, "exp": 1234, "skills": [...], "items": [...]}, ... }
var heroes: Dictionary = {}

# ─── Armies (dispatched from base) ───────────────────────────────────────────
# Format: { "army_001": {"composition": [...], "location": Vector2i, "state": "marching|fighting|returning"}, ... }
var armies: Dictionary = {}

# ─── Campaign Progress ───────────────────────────────────────────────────────
var current_mission: String = ""
var completed_missions: Array[String] = []
var current_chapter: int = 1

# ─── World Map ───────────────────────────────────────────────────────────────
var revealed_tiles: Array[Vector2i] = []
var discovered_resource_nodes: Array[String] = []

# ─── Player Settings ─────────────────────────────────────────────────────────
var settings: Dictionary = {
	"locale": "zh_CN",
	"master_volume": 1.0,
	"bgm_volume": 0.7,
	"sfx_volume": 0.9,
	"voice_volume": 0.8,
	"graphics_quality": "high",  # "low" / "medium" / "high"
	"vibration": true,
	"battle_speed_default": 1.0,
}

# ─── Stats / Telemetry ───────────────────────────────────────────────────────
var stats: Dictionary = {
	"total_play_time_sec": 0.0,
	"battles_won": 0,
	"battles_lost": 0,
	"buildings_built": 0,
	"units_trained": 0,
	"resources_collected": 0,
}


func _ready() -> void:
	play_session_id = "ses_%d" % Time.get_unix_time_from_system()
	print("[GameState] Initialized. Session: %s" % play_session_id)


# ─── Convenience accessors ───────────────────────────────────────────────────

func has_enough(cost: Dictionary) -> bool:
	for key: String in cost.keys():
		if resources.get(key, 0) < cost[key]:
			return false
	return true


func spend(cost: Dictionary) -> bool:
	if not has_enough(cost):
		return false
	for key: String in cost.keys():
		var old: int = resources[key]
		resources[key] = old - cost[key]
		EventBus.resource_changed.emit(key, resources[key], -cost[key])
	return true


func gain(reward: Dictionary) -> void:
	for key: String in reward.keys():
		var old: int = resources.get(key, 0)
		resources[key] = old + reward[key]
		EventBus.resource_changed.emit(key, resources[key], reward[key])


func is_tech_researched(tech_id: String) -> bool:
	return tech_id in researched_tech


func is_building_built(building_id: String) -> bool:
	return building_id in buildings


func get_building_stage(building_id: String) -> int:
	if not is_building_built(building_id):
		return 0
	return buildings[building_id].get("stage", 0)


# ─── Reset / Init for new game ───────────────────────────────────────────────

func reset_for_new_game() -> void:
	resources = {"gold": 500, "wood": 300, "food": 100, "mana_crystal": 0, "special": 0}
	buildings = {}
	researched_tech = []
	tech_in_progress = {}
	heroes = {}
	armies = {}
	current_mission = ""
	completed_missions = []
	current_chapter = 1
	revealed_tiles = []
	discovered_resource_nodes = []
	stats = {
		"total_play_time_sec": 0.0,
		"battles_won": 0,
		"battles_lost": 0,
		"buildings_built": 0,
		"units_trained": 0,
		"resources_collected": 0,
	}
	print("[GameState] Reset for new game.")


# ─── Serialization ───────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	return {
		"version": "0.0.1",
		"timestamp": Time.get_unix_time_from_system(),
		"player_name": player_name,
		"current_race": current_race,
		"resources": resources,
		"buildings": buildings,
		"researched_tech": researched_tech,
		"tech_in_progress": tech_in_progress,
		"heroes": heroes,
		"armies": armies,
		"current_mission": current_mission,
		"completed_missions": completed_missions,
		"current_chapter": current_chapter,
		"revealed_tiles": revealed_tiles,
		"discovered_resource_nodes": discovered_resource_nodes,
		"settings": settings,
		"stats": stats,
	}


func from_dict(data: Dictionary) -> void:
	player_name = data.get("player_name", "Commander")
	current_race = data.get("current_race", "human")
	resources = data.get("resources", {})
	buildings = data.get("buildings", {})
	researched_tech = data.get("researched_tech", [])
	tech_in_progress = data.get("tech_in_progress", {})
	heroes = data.get("heroes", {})
	armies = data.get("armies", {})
	current_mission = data.get("current_mission", "")
	completed_missions = data.get("completed_missions", [])
	current_chapter = data.get("current_chapter", 1)
	revealed_tiles = data.get("revealed_tiles", [])
	discovered_resource_nodes = data.get("discovered_resource_nodes", [])
	settings = data.get("settings", settings)
	stats = data.get("stats", stats)
