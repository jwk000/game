extends Node2D
class_name BattleScene
##
## BattleScene - The runtime battle orchestrator.
##
## M0 scope (T014):
##   - Spawn 3 Friendlies (left) vs 3 Enemies (right)
##   - Each unit auto-picks nearest enemy
##   - Detect victory: all enemies dead OR all friendlies dead
##   - HUD: live count of each side + result overlay
##   - Input: ESC = back to menu, R = restart, SPACE = pause/resume
##
## M1 scope (T100+): real pathfinding, ability bar, formation control, etc.
##
## Reference: docs/06-combat-skills/README.md §6.1, §6.5

# ─── Spawn Configuration ─────────────────────────────────────────────────────

const SQUIRE_PATH       := "res://resources/units/human/h1_squire.tres"
const LONGBOW_PATH      := "res://resources/units/human/h2_longbow.tres"
const PRIEST_PATH       := "res://resources/units/human/h3_field_priest.tres"
const SORCERESS_PATH    := "res://resources/units/human/h4_sorceress.tres"
const KNIGHT_PATH       := "res://resources/units/human/h5_silver_knight.tres"
const CATAPULT_PATH     := "res://resources/units/human/h6_catapult.tres"
const GRYPHON_PATH      := "res://resources/units/human/h7_gryphon_rider.tres"
const CAPTAIN_PATH      := "res://resources/units/human/h8_crusader_captain.tres"

## Friendly squad: list of dicts {data_path, offset from anchor}.
## Default formation: a balanced 5-unit squad with frontline tank, melee elite,
## ranged DPS, support, and aerial. Showcases all 4 attack types vs all 4 armors.
@export var friendly_squad: Array[Dictionary] = [
	{"data_path": KNIGHT_PATH,    "offset": Vector2(40, -100)},   # Front tank
	{"data_path": SQUIRE_PATH,    "offset": Vector2(20,    0)},   # Front melee
	{"data_path": LONGBOW_PATH,   "offset": Vector2(-60,  60)},   # Back ranged
	{"data_path": PRIEST_PATH,    "offset": Vector2(-100,  0)},   # Back support
	{"data_path": GRYPHON_PATH,   "offset": Vector2(-40, -120)},  # Flying flanker
]

## Enemy squad: mirror composition with magic+siege threats to test counter math.
@export var enemy_squad: Array[Dictionary] = [
	{"data_path": SQUIRE_PATH,    "offset": Vector2(-40, -100)},  # Front melee
	{"data_path": SQUIRE_PATH,    "offset": Vector2(-20,    0)},  # Front melee
	{"data_path": SORCERESS_PATH, "offset": Vector2(40,    60)},  # Magic vs Heavy = 200%
	{"data_path": LONGBOW_PATH,   "offset": Vector2(80,  -60)},   # Piercing vs Light = 200%
	{"data_path": CATAPULT_PATH,  "offset": Vector2(120,  120)},  # Siege threat
]

## Friendly spawn anchor (left side).
@export var friendly_anchor: Vector2 = Vector2(-380, 0)
## Enemy spawn anchor (right side).
@export var enemy_anchor: Vector2 = Vector2(380, 0)

# ─── State ───────────────────────────────────────────────────────────────────

var _friendly_units: Array[UnitBase] = []
var _enemy_units: Array[UnitBase] = []
var _battle_id: String = ""
var _battle_active: bool = false
var _result: String = ""  # "victory" / "defeat" / ""

# ─── Pathfinding Context (T100.6 / T100.7) ──────────────────────────────────
# Public properties — UnitBase reads these via Object.get() once context is
# registered (group "battle_scene"). Default: 30×30 grass map with origin
# centered on world (0,0) so the field straddles negative + positive coords.

var terrain_map: TerrainMap = null
var pathfinder: HexPathfinder = null
var boids: BoidsSteering = null

## World position of axial coord (0, 0). Default chosen to roughly center a
## 30×30 hex grid (tile_size=32) on the world origin given anchors at ±380.
## With pointy-top hexes:
##   axial (15, 15) at (0,0) origin = pixel (15*32*sqrt(3) + 7.5*32*sqrt(3), 15*48)
##                                  ≈ (1247, 720). So origin offset to center =
##                                  (-624, -360).
## We use slightly tighter offset to fit screen bounds.
## World-space pixel coordinate that maps to axial (0,0).
##
## With a 30x30 map at tile_size=32 (pointy-top hex), the map spans roughly
## (0,0) → (2412, 1392) in raw axial-to-pixel coordinates. To make the
## battle midline (where friendly_anchor and enemy_anchor are) land on the
## map's center column (axial q≈15, r≈15 → pixel (1247, 720)), we offset by
## the negative of that center. This puts the most-visible camera area
## (X=[-540,540], Y=[-960,960]) over the middle of the map where combat
## actually happens.
@export var world_origin: Vector2 = Vector2(-1247.0, -720.0)

## Debug overlay (hex grid visualization). F1 toggles visibility at runtime.
var _terrain_overlay: TerrainOverlay = null


## Used by UnitBase to gather neighbours for boids steering.
## Returns a fresh Array[UnitBase] of all live units across both factions.
func get_all_live_units() -> Array:
	var out: Array = []
	for u in _friendly_units:
		if u != null and is_instance_valid(u) and u.is_alive():
			out.append(u)
	for u in _enemy_units:
		if u != null and is_instance_valid(u) and u.is_alive():
			out.append(u)
	return out

# ─── Scene Children ──────────────────────────────────────────────────────────

@onready var _battlefield: Node2D = $Battlefield
@onready var _camera: Camera2D = $Camera2D
@onready var _hud: CanvasLayer = $HUD
@onready var _friendly_count_label: Label = $HUD/TopBar/HBox/FriendlyCount
@onready var _enemy_count_label: Label = $HUD/TopBar/HBox/EnemyCount
@onready var _status_label: Label = $HUD/TopBar/HBox/StatusLabel
@onready var _result_overlay: ColorRect = $HUD/ResultOverlay
@onready var _result_label: Label = $HUD/ResultOverlay/VBox/ResultText
@onready var _result_back_button: Button = $HUD/ResultOverlay/VBox/BackButton
@onready var _result_restart_button: Button = $HUD/ResultOverlay/VBox/RestartButton


# ─── Lifecycle ───────────────────────────────────────────────────────────────

func _ready() -> void:
	_battle_id = "battle_%d" % Time.get_ticks_msec()

	# Hide result overlay initially.
	_result_overlay.visible = false

	# Wire result buttons.
	_result_back_button.pressed.connect(_on_back_to_menu_pressed)
	_result_restart_button.pressed.connect(_on_restart_pressed)

	# Listen to EventBus for unit deaths.
	EventBus.unit_died.connect(_on_unit_died)

	# T100.6: Init pathfinding context BEFORE spawning units so they pick it up
	# on first physics tick. Default 30×30 grass map (no terrain features yet).
	# T100.7 will load scenario-specific terrain.
	_init_pathfinding_context()

	# Kick off the fight.
	_start_battle()


func _init_pathfinding_context() -> void:
	terrain_map = TerrainMap.new(30, 30)
	pathfinder = HexPathfinder.new()
	boids = BoidsSteering.new()
	# Register so UnitBase can find us via get_first_node_in_group.
	add_to_group("battle_scene")

	# T100.7: Place a few obstacles to demonstrate path-finding visually.
	# A row of mountains in the middle of the field that ground units must
	# detour around. Flying units (Gryphon) cross unimpeded.
	# Map is 30×30 with origin at world (-624, -360), tile_size=32.
	# Middle column is q=15. Place mountains q=15 r=8..21 (leaves gaps).
	for r in range(8, 22):
		terrain_map.set_terrain(Vector2i(15, r), GameEnums.TerrainType.MOUNTAIN)
	# A small lake (water) on the lower flank.
	for q in range(10, 14):
		for r in range(22, 26):
			terrain_map.set_terrain(Vector2i(q, r), GameEnums.TerrainType.WATER)
	# A patch of forest (slow but passable) on the upper flank.
	for q in range(17, 22):
		for r in range(4, 8):
			terrain_map.set_terrain(Vector2i(q, r), GameEnums.TerrainType.FOREST)

	# Build the debug overlay node. v0.0.3: visible by default so the milestone
	# capture / playtest can verify pathfinding around obstacles. F1 still
	# toggles it off if you want a "clean" battle view (e.g. for marketing).
	_terrain_overlay = TerrainOverlay.new()
	_terrain_overlay.tmap = terrain_map
	_terrain_overlay.tile_size = HexGrid.DEFAULT_TILE_SIZE
	_terrain_overlay.position = world_origin
	_terrain_overlay.visible = true
	# Higher alpha now that it's on by default — must compete with the dark
	# background ColorRect; 0.35 was tuned for editor-only debug peek.
	_terrain_overlay.alpha = 0.85
	# Parent to GroundGrid (a Node2D defined under BattleScene in the .tscn,
	# placed before Battlefield/units in scene order). This puts the overlay
	# above the solid Background ColorRect but below all unit visuals.
	var ground: Node = get_node_or_null("GroundGrid")
	if ground != null:
		ground.add_child(_terrain_overlay)
	else:
		# Fallback for unusual scene layouts (smoke tests / future refactor).
		add_child(_terrain_overlay)
		move_child(_terrain_overlay, 1)  # after Background, before everything else


func _exit_tree() -> void:
	# Defensive disconnect (in case ResetScene didn't run cleanly).
	if EventBus.unit_died.is_connected(_on_unit_died):
		EventBus.unit_died.disconnect(_on_unit_died)


func _input(event: InputEvent) -> void:
	if not _battle_active:
		return
	if event.is_action_pressed("ui_cancel"):
		_on_back_to_menu_pressed()

	# F1 toggles the debug terrain overlay (T100.7).
	if event is InputEventKey and event.pressed and not event.echo:
		var k: InputEventKey = event as InputEventKey
		if k.keycode == KEY_F1 and _terrain_overlay != null:
			_terrain_overlay.visible = not _terrain_overlay.visible
			print("[BattleScene] Terrain overlay: %s" % ("ON" if _terrain_overlay.visible else "OFF"))


# ─── Battle Setup ────────────────────────────────────────────────────────────

func _start_battle() -> void:
	_friendly_units.clear()
	_enemy_units.clear()
	_result = ""
	_battle_active = true

	# Spawn friendlies.
	for entry in friendly_squad:
		var unit: UnitBase = _spawn_one(
			entry["data_path"],
			GameEnums.Faction.FRIENDLY,
			friendly_anchor + entry["offset"],
		)
		if unit != null:
			_friendly_units.append(unit)

	# Spawn enemies.
	for entry in enemy_squad:
		var unit: UnitBase = _spawn_one(
			entry["data_path"],
			GameEnums.Faction.ENEMY,
			enemy_anchor + entry["offset"],
		)
		if unit != null:
			_enemy_units.append(unit)

	# After all units exist, assign initial targets.
	_assign_initial_targets()

	# Notify EventBus & HUD.
	EventBus.battle_started.emit(_battle_id)
	_update_hud()
	print("[BattleScene] Battle started: %d friendlies vs %d enemies" % [
		_friendly_units.size(), _enemy_units.size(),
	])


func _spawn_one(data_path: String, faction: GameEnums.Faction, pos: Vector2) -> UnitBase:
	var unit_data: UnitData = load(data_path) as UnitData
	if unit_data == null:
		push_error("[BattleScene] Failed to load %s" % data_path)
		return null
	return UnitBase.spawn(unit_data, faction, pos, _battlefield)


## Each unit picks its nearest live enemy as target (M0 simple targeting).
func _assign_initial_targets() -> void:
	# Live (instance-valid + alive) candidate snapshots.
	var live_friends: Array[UnitBase] = _live_only(_friendly_units)
	var live_enemies: Array[UnitBase] = _live_only(_enemy_units)
	for unit in live_friends:
		_pick_nearest_target(unit, live_enemies)
	for unit in live_enemies:
		_pick_nearest_target(unit, live_friends)


## Filter out null and previously-freed entries.
## Godot 4: queue_free() schedules destruction; refs in arrays linger until cleaned.
func _live_only(units: Array[UnitBase]) -> Array[UnitBase]:
	var out: Array[UnitBase] = []
	for u in units:
		if u != null and is_instance_valid(u) and u.is_alive():
			out.append(u)
	return out


func _pick_nearest_target(unit: UnitBase, candidates: Array[UnitBase]) -> void:
	if unit == null or not is_instance_valid(unit) or not unit.is_alive():
		return
	var best: UnitBase = null
	var best_dist: float = INF
	for c in candidates:
		if c == null or not is_instance_valid(c) or not c.is_alive():
			continue
		var d: float = unit.distance_to_unit(c)
		if d < best_dist:
			best = c
			best_dist = d
	unit.set_target(best)


# ─── Death Handling ──────────────────────────────────────────────────────────

func _on_unit_died(unit: Node, _killer: Node) -> void:
	if not _battle_active:
		return
	if unit not in _friendly_units and unit not in _enemy_units:
		return  # Not our unit.

	print("[BattleScene] Unit died: %s" % unit)
	_update_hud()

	# Re-target survivors.
	_assign_initial_targets()

	# Check victory/defeat.
	if _count_alive(_enemy_units) == 0:
		_finish_battle("victory")
	elif _count_alive(_friendly_units) == 0:
		_finish_battle("defeat")


func _count_alive(units: Array[UnitBase]) -> int:
	var n: int = 0
	for u in units:
		if u != null and is_instance_valid(u) and u.is_alive():
			n += 1
	return n


func _finish_battle(result: String) -> void:
	if not _battle_active:
		return
	_battle_active = false
	_result = result

	var stats := {
		"friendly_alive": _count_alive(_friendly_units),
		"enemy_alive": _count_alive(_enemy_units),
		"battle_id": _battle_id,
	}
	EventBus.battle_ended.emit(_battle_id, result, stats)

	print("[BattleScene] Battle ended: %s | %s" % [result, stats])

	# Show result overlay.
	_show_result_overlay(result)


# ─── HUD ─────────────────────────────────────────────────────────────────────

func _update_hud() -> void:
	var f_alive: int = _count_alive(_friendly_units)
	var e_alive: int = _count_alive(_enemy_units)
	_friendly_count_label.text = "🟦 %d/%d" % [f_alive, _friendly_units.size()]
	_enemy_count_label.text = "🟥 %d/%d" % [e_alive, _enemy_units.size()]
	if _battle_active:
		_status_label.text = "FIGHTING"
		_status_label.modulate = Color(0.95, 0.85, 0.10)
	else:
		_status_label.text = _result.to_upper()
		_status_label.modulate = Color(0.20, 0.85, 0.30) if _result == "victory" else Color(0.95, 0.30, 0.30)


func _show_result_overlay(result: String) -> void:
	_result_overlay.visible = true
	if result == "victory":
		_result_label.text = "VICTORY!"
		_result_label.modulate = Color(0.30, 0.85, 0.30)
	else:
		_result_label.text = "DEFEAT"
		_result_label.modulate = Color(0.95, 0.30, 0.30)


# ─── UI Callbacks ────────────────────────────────────────────────────────────

func _on_back_to_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


func _on_restart_pressed() -> void:
	get_tree().reload_current_scene()
