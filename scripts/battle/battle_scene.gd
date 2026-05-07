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

## v0.0.10 T130 — Squad presets for the three official test battles.
## Each preset is a self-contained dict with all the data BattleScene
## needs to build the encounter; the inherited test_battles/*.tscn files
## just override `preset_id` to pick one. The preset shape is:
##   battle_label  : String, displayed in the HUD HintLabel
##   friendly_squad: Array[Dictionary] of {data_path, offset}
##   enemy_squad   : Array[Dictionary] of {data_path, offset}
##   friendly_anchor: Vector2
##   enemy_anchor   : Vector2
##
## Why a const dict (not separate .tres files)?
##   - Squad layouts are 95% pixel offsets + unit ids, both trivially
##     diff-able as plain text in the same place as the loader logic.
##   - Keeps unit tests trivial: assert SQUAD_PRESETS["MINI"].friendly_squad.size() == 3
##     rather than load() + chase typed Resource fields.
##   - .tres would shine if non-engineers were authoring layouts; we
##     are 100% engineer-driven for the foreseeable future.
##
## DEFAULT mirrors the legacy hard-coded 5v5 layout so empty preset_id
## (i.e. someone running BattleScene directly) still works as before.
const SQUAD_PRESETS := {
	"MINI": {
		"battle_label": "Mini Skirmish · 3v3",
		# 3v3: pure footmen + 1 ranged each side. Built to finish in
		# ~10s and showcase basic targeting / hit-flash / corpse fade
		# without information overload. Good first-time-player pick.
		"friendly_squad": [
			{"data_path": KNIGHT_PATH,  "offset": Vector2(  0, -60)},  # Tank
			{"data_path": SQUIRE_PATH,  "offset": Vector2(  0,  60)},  # Melee
			{"data_path": LONGBOW_PATH, "offset": Vector2(-80,   0)},  # Ranged
		],
		"enemy_squad": [
			{"data_path": SQUIRE_PATH,  "offset": Vector2(  0, -60)},  # Melee
			{"data_path": SQUIRE_PATH,  "offset": Vector2(  0,  60)},  # Melee
			{"data_path": LONGBOW_PATH, "offset": Vector2( 80,   0)},  # Ranged
		],
		"friendly_anchor": Vector2(-600, 0),
		"enemy_anchor":    Vector2( 600, 0),
	},
	"STANDARD": {
		"battle_label": "Standard Battle · 5v5",
		# 5v5: matches the legacy default (tank/melee/ranged/support/
		# flying) vs (2 melee/sorceress/archer/siege). Covers all four
		# attack types vs all four armor classes — the canonical
		# regression encounter.
		"friendly_squad": [
			{"data_path": KNIGHT_PATH,    "offset": Vector2( 40, -100)},
			{"data_path": SQUIRE_PATH,    "offset": Vector2( 20,    0)},
			{"data_path": LONGBOW_PATH,   "offset": Vector2(-60,   60)},
			{"data_path": PRIEST_PATH,    "offset": Vector2(-100,   0)},
			{"data_path": GRYPHON_PATH,   "offset": Vector2(-40, -120)},
		],
		"enemy_squad": [
			{"data_path": SQUIRE_PATH,    "offset": Vector2(-40, -100)},
			{"data_path": SQUIRE_PATH,    "offset": Vector2(-20,    0)},
			{"data_path": SORCERESS_PATH, "offset": Vector2( 40,   60)},
			{"data_path": LONGBOW_PATH,   "offset": Vector2( 80,  -60)},
			{"data_path": CATAPULT_PATH,  "offset": Vector2(120,  120)},
		],
		"friendly_anchor": Vector2(-950, 0),
		"enemy_anchor":    Vector2( 950, 0),
	},
	"HERO": {
		"battle_label": "Hero Engagement · 8v8",
		# 8v8: maximum-roster show-piece. Adds the Crusader Captain
		# elite as the friendly leader + a second priest for sustain;
		# enemy mirrors with their own captain + extra siege. Built to
		# stress-test pathfinding (16 active boids), Auto-Cast, and
		# the result panel's stat aggregation under heavier counts.
		# Wider anchors keep both formations from clipping into one
		# another at spawn.
		"friendly_squad": [
			{"data_path": CAPTAIN_PATH,   "offset": Vector2( 40, -160)},
			{"data_path": KNIGHT_PATH,    "offset": Vector2( 40,    0)},
			{"data_path": SQUIRE_PATH,    "offset": Vector2( 20,  120)},
			{"data_path": LONGBOW_PATH,   "offset": Vector2(-80,  -80)},
			{"data_path": LONGBOW_PATH,   "offset": Vector2(-80,   80)},
			{"data_path": PRIEST_PATH,    "offset": Vector2(-140,   0)},
			{"data_path": SORCERESS_PATH, "offset": Vector2(-180,  60)},
			{"data_path": GRYPHON_PATH,   "offset": Vector2(-60, -200)},
		],
		"enemy_squad": [
			{"data_path": CAPTAIN_PATH,   "offset": Vector2(-40, -160)},
			{"data_path": KNIGHT_PATH,    "offset": Vector2(-40,    0)},
			{"data_path": SQUIRE_PATH,    "offset": Vector2(-20,  120)},
			{"data_path": SQUIRE_PATH,    "offset": Vector2(  0, -120)},
			{"data_path": LONGBOW_PATH,   "offset": Vector2( 80,  -80)},
			{"data_path": SORCERESS_PATH, "offset": Vector2(120,   60)},
			{"data_path": CATAPULT_PATH,  "offset": Vector2(160,  150)},
			{"data_path": GRYPHON_PATH,   "offset": Vector2( 60, -220)},
		],
		"friendly_anchor": Vector2(-1100, 0),
		"enemy_anchor":    Vector2( 1100, 0),
	},
}

## v0.0.10 T130 — preset selector. Inherited test_battles/*.tscn files
## set this to MINI / STANDARD / HERO; if left empty, BattleScene falls
## back to the @export friendly_squad / enemy_squad below (legacy path).
@export var preset_id: String = ""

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
## v0.0.5: scaled with tile_size 32→80 (was ±380). Camera now follows the
## hero, so units can spawn farther apart without the player losing sight
## of the action.
@export var friendly_anchor: Vector2 = Vector2(-950, 0)
## Enemy spawn anchor (right side).
@export var enemy_anchor: Vector2 = Vector2(950, 0)

## v0.0.10 T130 — battle label shown in the HintLabel ('Mini Skirmish ·
## 3v3' etc.). Auto-populated when preset_id resolves; empty string ⇒
## leave the .tscn default ('ESC = Back to Menu | M0 Combat Demo').
var battle_label: String = ""

# ─── State ───────────────────────────────────────────────────────────────────

var _friendly_units: Array[UnitBase] = []
var _enemy_units: Array[UnitBase] = []
var _battle_id: String = ""
var _battle_active: bool = false
var _result: String = ""  # "victory" / "defeat" / ""

# v0.0.9 T122 — battle-wide stats accumulators for the result panel.
# We populate these by subscribing to EventBus.unit_damaged + .unit_died
# in _ready, and partition events by faction membership in our local
# _friendly_units / _enemy_units arrays. The accumulators are reset on
# every _start_battle (restart re-zeroes them).
var _battle_started_at_ms: int = 0
var _dmg_dealt_to_enemy: int = 0      # Damage from FRIENDLY → ENEMY
var _dmg_taken_by_friendly: int = 0   # Damage from ENEMY → FRIENDLY
var _friendly_kills: int = 0          # Enemies killed by friendlies
var _friendly_deaths: int = 0         # Friendlies killed

# v0.0.11 T120-B — wall-clock-perceived battle elapsed seconds. Increments
# in _process(delta) when the battle is active AND not paused; ignores
# TimeManager.get_speed() so a 4× battle still ticks 1 real second per
# 1 displayed second (matches player intuition + the v0.0.7 dev-note that
# "speed is for fast-forward, not for time-warp"). Frozen on _finish_battle
# so the final duration reading on the HUD matches the result panel.
var _elapsed_battle_s: float = 0.0

# v0.0.14 T122-C — per-unit stats accumulator for the MVP picker.
# Keyed by str(unit.get_instance_id()) so the same unit_id ("h2_silver_knight")
# spawned twice doesn't collide. Each entry is a Dictionary matching the
# shape BattleMvpScorer.pick_mvp expects:
#   { instance_id, unit_id, display_name, race, faction,
#     kills, dmg_dealt, dmg_taken, alive }
# The MVP row uses these to render the badge; the regular faction-wide
# accumulators (_friendly_kills etc.) stay as the source for the dual-
# value stats grid because they're cheaper and history-stable.
var _per_unit_stats: Dictionary = {}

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
## v0.0.5: tile_size bumped 32 → 80 so map center recomputed.
## With a 30×30 map at tile_size=80 (pointy-top hex), the map spans
## roughly (0,0) → (6029, 3480) in raw axial-to-pixel coordinates.
## axial(15, 15) (map center) → pixel (~3117, ~1800). We offset by the
## negative of that center so the battle midline (axial q≈15) lands on
## world (0, 0). The horizontal viewport at 1920×1080 zoom=1.0 covers
## X∈[-960,960] / Y∈[-540,540] — the full map (6029×3480) is bigger
## than the camera view, hence the new hero-follow camera in v0.0.5.
@export var world_origin: Vector2 = Vector2(-3117.0, -1800.0)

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
# v0.0.11 T120-B — kill counter + duration timer added to the existing
# TopBar HBox. Use get_node_or_null so older inherited test_battles/*.tscn
# instances (cached before the .tscn update) don't crash on startup; in
# practice the inherited scenes pick up the new children automatically
# via Godot's .tscn diff rules, so this is belt-and-braces only.
@onready var _kills_label: Label = get_node_or_null("HUD/TopBar/HBox/KillsLabel") as Label
@onready var _duration_label: Label = get_node_or_null("HUD/TopBar/HBox/DurationLabel") as Label
# v0.0.13 T120-D — speed indicator label. Same get_node_or_null forward-
# compat trick as kills/duration: inherited test_battles/*.tscn picked up
# the new child automatically but defensive null-check keeps single-test
# instantiation paths (and hand-built fixtures) from crashing.
@onready var _speed_label: Label = get_node_or_null("HUD/TopBar/HBox/SpeedLabel") as Label
@onready var _hint_label: Label = $HUD/HintLabel
# v0.0.9 T122 — battle result panel (replaces the old ResultOverlay
# label-only placeholder). Built at runtime so the .tscn stays small
# and unit tests can instantiate it standalone.
var _result_panel: BattleResultPanel = null

# v0.0.8 T120 — battle time-control panel (right-top corner).
# Built at runtime so we don't have to hand-edit the .tscn for every
# style tweak; SpeedPanel.gd owns its own layout.
var _speed_panel: SpeedPanel = null

# v0.0.8 T120 — click-to-select adapter and the stats panel that
# subscribes to its events. UnitSelector lives under BattleScene (Node2D
# tree) so it can pull world transforms; UnitInfoPanel lives under HUD
# (CanvasLayer) so it renders above the world.
var _unit_selector: UnitSelector = null
var _unit_info_panel: UnitInfoPanel = null

# v0.0.20 T133 — battle SFX conductor. Subscribes to EventBus signals
# and pumps routed paths into AudioManager.play_sfx. Held as a member
# only so we can null-check on _exit_tree; it self-cleans up via
# scene-tree parenting.
var _sfx_conductor: BattleSfxConductor = null


# ─── Lifecycle ───────────────────────────────────────────────────────────────

func _ready() -> void:
	_battle_id = "battle_%d" % Time.get_ticks_msec()

	# v0.0.10 T130 — apply squad preset if one was selected (the
	# inherited test_battles/*.tscn files set preset_id). Done before
	# any HUD setup so the HintLabel can show the right title from
	# frame 0. Unknown preset_id falls back gracefully to the @export
	# defaults with a warning, so a typo in scene metadata doesn't
	# silently break the encounter.
	_apply_squad_preset()

	# Listen to EventBus for unit deaths.
	EventBus.unit_died.connect(_on_unit_died)
	# v0.0.9 T122 — also listen for damage events to feed the result panel.
	# We don't compute these from HP deltas because heals would distort
	# the figures; raw unit_damaged emits = total inflicted damage.
	EventBus.unit_damaged.connect(_on_unit_damaged)

	# v0.0.9 T122 — install the result panel before _start_battle so it
	# is ready to receive battle_ended (defensive — in practice the
	# fight runs many seconds, plenty of time for any subscriber to
	# connect, but cheap insurance).
	_setup_battle_result_panel()

	# v0.0.8 T120 — install the SpeedPanel into the HUD CanvasLayer.
	# Built before _start_battle so the player sees the controls from
	# t=0 even if they want to start in slow-mo.
	_setup_speed_panel()

	# v0.0.8 T120 — info panel + click-to-select.
	# UnitInfoPanel sits in the HUD (CanvasLayer, screen-space). The
	# selector is a plain Node child of BattleScene because it just
	# routes input and reads our get_all_live_units().
	_setup_unit_info_panel()
	_setup_unit_selector()

	# v0.0.20 T133 — instantiate the SFX conductor. It subscribes to
	# EventBus battle signals on its own _ready and pushes routed
	# paths into AudioManager.play_sfx. AudioManager silent-fails on
	# missing files, so this is safe to ship before the audio
	# sub-team ships sfx_combat_*.wav etc.
	_setup_battle_sfx_conductor()

	# T100.6: Init pathfinding context BEFORE spawning units so they pick it up
	# on first physics tick. Default 30×30 grass map (no terrain features yet).
	# T100.7 will load scenario-specific terrain.
	_init_pathfinding_context()

	# v0.0.13 T120-D — wire the SpeedLabel to TimeManager state. Three
	# EventBus signals trigger the same refresh callback because all
	# three feed into one display string + color computed at refresh
	# time from TimeManager.get_speed() / is_paused(). Doing the read
	# inside the callback (instead of trusting signal payloads) means
	# the label is always consistent with whatever TimeManager.reset()
	# / set_speed_index / set_paused did most recently, even if the
	# signals fire out of order during teardown.
	EventBus.battle_speed_changed.connect(_on_speed_changed)
	EventBus.battle_paused.connect(_on_speed_or_pause_changed)
	EventBus.battle_resumed.connect(_on_speed_or_pause_changed)
	# Initial paint so the label starts at the right tier even before
	# the first signal fires (TimeManager is at default 1× by the time
	# we get here, so this is just rendering "⏱ 1×" in purple).
	_refresh_speed_label()

	# Kick off the fight.
	_start_battle()


## v0.0.10 T130 — resolve preset_id into squad/anchor/label fields.
## Called from _ready BEFORE _start_battle and BEFORE any @onready
## node access so it's safe to mutate friendly_squad/enemy_squad here.
##
## Behavior:
##   - preset_id == ""           → no-op, keep @export defaults
##   - preset_id ∈ SQUAD_PRESETS → overwrite all 5 affected fields
##                                  (friendly_squad / enemy_squad /
##                                  friendly_anchor / enemy_anchor /
##                                  battle_label) and update HintLabel
##   - preset_id unknown         → push_warning, leave @export defaults
##                                  intact (defensive — typo in scene
##                                  metadata shouldn't crash production)
func _apply_squad_preset() -> void:
	if preset_id == "":
		return
	if not SQUAD_PRESETS.has(preset_id):
		push_warning("[BattleScene] Unknown preset_id '%s'; falling back to @export defaults. Valid: %s"
			% [preset_id, SQUAD_PRESETS.keys()])
		return
	var preset: Dictionary = SQUAD_PRESETS[preset_id]
	# Build typed Array[Dictionary] manually because plain Array.duplicate()
	# returns a Variant Array which can't be assigned back to a typed
	# export field. We also want a deep-ish copy so two BattleScene
	# instances loading the same preset don't share squad refs (would
	# break restart-and-mutate paths if any setup code mutated entries).
	friendly_squad = _typed_squad(preset.get("friendly_squad", []))
	enemy_squad    = _typed_squad(preset.get("enemy_squad", []))
	friendly_anchor = preset.get("friendly_anchor", friendly_anchor)
	enemy_anchor    = preset.get("enemy_anchor", enemy_anchor)
	battle_label    = String(preset.get("battle_label", ""))
	# HintLabel update is deferred to a frame-1 call_deferred because
	# @onready vars haven't bound yet at this point in _ready (we run
	# before they would auto-resolve). The deferred call lands after
	# _ready completes and all @onready bindings have fired.
	if battle_label != "":
		call_deferred("_apply_battle_label_to_hud")


## Helper: copy a plain Array of dicts into a typed Array[Dictionary],
## duplicating each dict so callers don't share references with the
## SQUAD_PRESETS const tree. The const dict literal is immutable in
## practice (GDScript treats const Dictionary as read-only), but
## duplicating defends against accidental future mutation paths.
func _typed_squad(raw: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in raw:
		if entry is Dictionary:
			out.append((entry as Dictionary).duplicate())
	return out


func _apply_battle_label_to_hud() -> void:
	# Defensive — if the HUD got torn down between _ready and the
	# deferred call (e.g. test that changes scene immediately), bail.
	if _hint_label == null or not is_instance_valid(_hint_label):
		return
	_hint_label.text = battle_label


func _init_pathfinding_context() -> void:
	terrain_map = TerrainMap.new(30, 30)
	pathfinder = HexPathfinder.new()
	boids = BoidsSteering.new()
	# Register so UnitBase can find us via get_first_node_in_group.
	add_to_group("battle_scene")

	# T100.7: Place a few obstacles to demonstrate path-finding visually.
	# A row of mountains in the middle of the field that ground units must
	# detour around. Flying units (Gryphon) cross unimpeded.
	# v0.0.5: Map is 30×30 with origin at world (-3117,-1800), tile_size=80.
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
	# v0.0.7 T113-A — drop screen-shake hook too.
	if EventBus.unit_damaged.is_connected(_on_any_unit_damaged):
		EventBus.unit_damaged.disconnect(_on_any_unit_damaged)
	# v0.0.13 T120-D — drop SpeedLabel hooks. Three signals to release.
	if EventBus.battle_speed_changed.is_connected(_on_speed_changed):
		EventBus.battle_speed_changed.disconnect(_on_speed_changed)
	if EventBus.battle_paused.is_connected(_on_speed_or_pause_changed):
		EventBus.battle_paused.disconnect(_on_speed_or_pause_changed)
	if EventBus.battle_resumed.is_connected(_on_speed_or_pause_changed):
		EventBus.battle_resumed.disconnect(_on_speed_or_pause_changed)
	# v0.0.8 T120 — reset TimeManager so a paused or 4× battle doesn't
	# leak into the menu / next scene. Engine.time_scale is process-wide.
	if Engine.has_singleton("TimeManager") or get_node_or_null("/root/TimeManager") != null:
		TimeManager.reset()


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

	# v0.0.9 T122 — reset stats accumulators (handles restart correctly).
	_battle_started_at_ms = Time.get_ticks_msec()
	_dmg_dealt_to_enemy = 0
	_dmg_taken_by_friendly = 0
	_friendly_kills = 0
	_friendly_deaths = 0
	# v0.0.11 T120-B — reset battle-time accumulator so a Restart from
	# the result panel doesn't carry over the prior fight's timer.
	_elapsed_battle_s = 0.0
	# v0.0.14 T122-C — fresh per-unit stats; populated below right after
	# each successful spawn so MVP scoring sees every unit even if no
	# damage events ever fire (defensive — empty dict still produces a
	# valid empty MVP, but having the entries lets the result panel
	# show "K 0 · D 0 · T 0" gracefully if needed for debug).
	_per_unit_stats = {}

	# Spawn friendlies.
	for entry in friendly_squad:
		var unit: UnitBase = _spawn_one(
			entry["data_path"],
			GameEnums.Faction.FRIENDLY,
			friendly_anchor + entry["offset"],
		)
		if unit != null:
			_friendly_units.append(unit)
			_init_per_unit_stats(unit, GameEnums.Faction.FRIENDLY)

	# Spawn enemies.
	for entry in enemy_squad:
		var unit: UnitBase = _spawn_one(
			entry["data_path"],
			GameEnums.Faction.ENEMY,
			enemy_anchor + entry["offset"],
		)
		if unit != null:
			_enemy_units.append(unit)
			_init_per_unit_stats(unit, GameEnums.Faction.ENEMY)

	# After all units exist, assign initial targets.
	_assign_initial_targets()

	# v0.0.5: Pick the "hero" — first live friendly unit — for camera follow.
	# friendly_squad[0] is Silver Knight by default (frontline tank, naturally
	# at the leading edge of the formation, makes a sensible camera focus).
	# If it dies mid-battle, _pick_camera_target() picks the next available
	# friendly so the camera doesn't strand on a corpse.
	_setup_camera_follow()

	# Notify EventBus & HUD.
	EventBus.battle_started.emit(_battle_id)
	_update_hud()
	print("[BattleScene] Battle started: %d friendlies vs %d enemies" % [
		_friendly_units.size(), _enemy_units.size(),
	])


# ─── Camera Hero-Follow (v0.0.5) ─────────────────────────────────────────────

## The unit the camera currently tracks. Promoted from friendly_squad[0]
## (Silver Knight) on battle start; re-elected when the hero dies.
var _camera_target: UnitBase = null

## v0.0.7 T113-A — runtime screen-shake driver, attached to _camera as a
## child so it dies with the scene. Drives Camera2D.offset; composes
## additively with the per-frame _camera.global_position write in _process.
var _camera_shake: CameraShake = null

## Configure Godot's built-in Camera2D smoothing + drag margins, then bind
## the camera to the first live friendly unit.
func _setup_camera_follow() -> void:
	if _camera == null:
		return
	# Position smoothing — Godot's built-in exponential ease. Speed is in
	# units of "pixels per second of catch-up at full distance"; 5.0 gives
	# a comfortable lag (~0.2s) without feeling rubbery.
	_camera.position_smoothing_enabled = true
	_camera.position_smoothing_speed = 5.0
	# Drag margins keep the hero in a comfortable central zone before the
	# camera bothers to pan. Without this, the camera wobbles on every
	# small velocity change.
	_camera.drag_horizontal_enabled = true
	_camera.drag_vertical_enabled = true
	_camera.drag_left_margin = 0.2
	_camera.drag_right_margin = 0.2
	_camera.drag_top_margin = 0.2
	_camera.drag_bottom_margin = 0.2
	# Lock camera within the world map bounds so we never pan to grey void.
	# Map spans world (-3117 + tile_size_offset, -1800) → (+2912, +1680).
	# Pad inward by half-viewport so the camera CENTER stops before the edge.
	var vp: Vector2 = Vector2(1920, 1080)
	var half_vp: Vector2 = vp * 0.5
	# tile_size px buffer beyond world_origin so we don't clip the outer ring.
	var ts: float = HexGrid.DEFAULT_TILE_SIZE
	_camera.limit_left = int(world_origin.x - ts)
	_camera.limit_top = int(world_origin.y - ts)
	# Map width = 30 hex columns on a pointy-top grid.
	# Pixel right edge: 80 * sqrt(3) * (29 + 14.5) + tile_size buffer.
	_camera.limit_right = int(world_origin.x + ts * sqrt(3.0) * (29.0 + 14.5) + ts)
	_camera.limit_bottom = int(world_origin.y + ts * 1.5 * 29.0 + ts)
	# Pick initial hero.
	_pick_camera_target()
	# v0.0.7 T113-A — install screen-shake driver on the same camera.
	_setup_screen_shake()


## v0.0.8 T120 — instantiate SpeedPanel and parent it under the HUD
## CanvasLayer so it renders above the world / Battlefield. SpeedPanel
## owns all of its own layout / styling / EventBus wiring; we just
## attach it. No state is stored beyond the _speed_panel reference,
## which is used by tests and (in the future) for a "hide HUD"
## screenshot mode.
func _setup_speed_panel() -> void:
	if _hud == null:
		return
	_speed_panel = SpeedPanel.new()
	_speed_panel.name = "SpeedPanel"
	_hud.add_child(_speed_panel)


## v0.0.8 T120 — info panel for the currently-selected unit (bottom-left).
## Like SpeedPanel, owns its own layout/styling and listens to EventBus.
## Initially hidden; shown by EventBus.unit_selected from UnitSelector.
func _setup_unit_info_panel() -> void:
	if _hud == null:
		return
	_unit_info_panel = UnitInfoPanel.new()
	_unit_info_panel.name = "UnitInfoPanel"
	_hud.add_child(_unit_info_panel)


## v0.0.9 T122 — battle result panel. Lives in HUD CanvasLayer above
## the world; subscribes to EventBus.battle_ended itself, but we still
## hold a ref so we can wire its restart_pressed / back_pressed
## actions to the existing scene-change callbacks.
func _setup_battle_result_panel() -> void:
	if _hud == null:
		return
	_result_panel = BattleResultPanel.new()
	_result_panel.name = "BattleResultPanel"
	_hud.add_child(_result_panel)
	# Route the panel's actions into the BattleScene callbacks. Doing
	# the routing in BattleScene (not in the panel) means the panel
	# stays unit-testable without a SceneTree.change_scene_to_file path.
	_result_panel.restart_pressed.connect(_on_restart_pressed)
	_result_panel.back_pressed.connect(_on_back_to_menu_pressed)


## v0.0.8 T120 — click-to-select adapter. Routes mouse/touch input into
## EventBus.unit_selected events. The actual hit-test uses BattleScene's
## get_all_live_units() so we stay decoupled from how units are stored.
func _setup_unit_selector() -> void:
	_unit_selector = UnitSelector.new()
	_unit_selector.name = "UnitSelector"
	_unit_selector.battle_scene = self
	_unit_selector.camera = _camera
	add_child(_unit_selector)


## v0.0.20 T133 — install the battle SFX conductor. The conductor
## subscribes to EventBus battle signals (unit_damaged / unit_died /
## battle_ended / battle_paused / battle_resumed / battle_speed_changed)
## and routes them through BattleSfxRouter to AudioManager.play_sfx.
##
## Why it's a child of BattleScene + not an autoload:
##   - State (per-path last-play timestamps for throttling) is
##     battle-scoped — restarting clears the throttle window
##     naturally because the old Conductor queue_free's with the
##     old BattleScene.
##   - Lets multiple Conductors coexist if a future scenario nests
##     battles (training-room previews etc.).
##   - Pure-data routing logic lives in BattleSfxRouter (RefCounted,
##     all static) so the policy is unit-testable without a Node.
func _setup_battle_sfx_conductor() -> void:
	_sfx_conductor = BattleSfxConductor.new()
	_sfx_conductor.name = "BattleSfxConductor"
	add_child(_sfx_conductor)


## v0.0.7 T113-A — set up the CameraShake child and wire it to
## EventBus.unit_damaged. Tuned so basic ranged hits give a faint pulse
## and big splash hits give a noticeable thump (see _on_any_unit_damaged
## for the per-event intensity mapping).
func _setup_screen_shake() -> void:
	if _camera == null:
		return
	_camera_shake = CameraShake.new()
	_camera_shake.camera = _camera
	# Tighter than the default — battlefield is dense, lots of small hits;
	# we want texture not earthquakes.
	_camera_shake.max_amplitude_px = 8.0
	_camera_shake.decay_per_sec = 2.5
	_camera.add_child(_camera_shake)
	# Connect the global hit signal. Disconnected in _exit_tree alongside
	# the unit_died handler.
	if not EventBus.unit_damaged.is_connected(_on_any_unit_damaged):
		EventBus.unit_damaged.connect(_on_any_unit_damaged)


## EventBus.unit_damaged callback — kicks the camera shake by an amount
## proportional to the size of the hit relative to the victim's max HP.
##
## Mapping (intentionally ramped, not linear):
##   damage_pct < 5%   → 0.10 trauma   (soft tap, e.g. arrow vs Knight)
##   damage_pct < 15%  → 0.25 trauma   (typical melee thump)
##   damage_pct < 35%  → 0.45 trauma   (heavy hit, e.g. mage burst)
##   damage_pct ≥ 35%  → 0.70 trauma   (catapult / hero ult on a tank)
##
## Splash impacts emit one unit_damaged per affected unit, so a catapult
## hit on 4 squires fires 4 callbacks — but `kick()` uses max-of-trauma
## semantics, so they merge into one big shake instead of stacking 4×.
func _on_any_unit_damaged(unit: Node, amount: int, _source: Node) -> void:
	if _camera_shake == null or unit == null or not is_instance_valid(unit):
		return
	# Defensive: not all unit-like nodes carry a `data` field with max_hp.
	# Skip cleanly if so (probably a fake test fixture firing the bus).
	if not (unit is UnitBase):
		return
	var ub: UnitBase = unit as UnitBase
	if ub.data == null or ub.data.max_hp <= 0:
		return
	var pct: float = float(amount) / float(ub.data.max_hp)
	var intensity: float
	if pct < 0.05:
		intensity = 0.10
	elif pct < 0.15:
		intensity = 0.25
	elif pct < 0.35:
		intensity = 0.45
	else:
		intensity = 0.70
	_camera_shake.kick(intensity)
	# v0.0.17 T120-F — pop a floating damage number above the victim
	# so players can read individual hit values without scrubbing the
	# HP bar. Spawned on the BattleScene root so they share the world
	# transform with the unit but aren't parented to it (would get
	# freed alongside the unit on death — defeats the purpose for the
	# killing blow).
	_spawn_floating_damage_label(ub, amount)


## v0.0.17 T120-F — instantiate a FloatingDamageLabel at the victim's
## current world position + an upward offset so the text appears above
## the unit's head, not on top of their sprite. The label self-frees
## via tween, so we don't track it.
##
## Why we don't reuse a pool: each label lives 0.6s and a busy 8v8
## fight produces ~5 labels/s peak, so steady-state is ~3 active —
## the queue_free + create_tween churn is negligible compared to a
## pool's added complexity. Profile-confirm in M3 if it shows up.
const FLOATING_DMG_OFFSET_Y: float = -40.0


func _spawn_floating_damage_label(unit: UnitBase, amount: int) -> void:
	if amount <= 0:
		return
	if unit == null or not is_instance_valid(unit):
		return
	var label: FloatingDamageLabel = FloatingDamageLabel.new()
	# Add to the BattleScene tree (this) so the label inherits the
	# world transform from the same root as units. Adding to a HUD
	# CanvasLayer would put the label in screen space and we'd need to
	# project the unit's world coord every frame to track the moving
	# target — overkill for a 0.6s effect.
	add_child(label)
	# v0.0.18 T120-G — spawn jitter so consecutive hits on the same
	# unit don't stack labels on a single vertical line. Pass null
	# RNG so we use the global one (visual noise, non-deterministic
	# is fine).
	var jitter: Vector2 = FloatingDamageLabel.compute_spawn_jitter()
	label.global_position = unit.global_position \
			+ Vector2(0, FLOATING_DMG_OFFSET_Y) + jitter
	label.setup(amount)


## Snap camera onto the highest-priority live friendly. Called from
## _setup_camera_follow + whenever the current hero dies.
func _pick_camera_target() -> void:
	if _camera == null:
		return
	# Prefer the first squad slot (tank, by convention). If dead, walk
	# through the squad in order until we find a live unit.
	for u in _friendly_units:
		if u != null and is_instance_valid(u) and u.is_alive():
			_camera_target = u
			return
	# All friendlies dead — leave camera where it is (battle ending anyway).
	_camera_target = null


## _process drives the per-frame camera position update. Camera2D's built-in
## smoothing handles the easing.
##
## v0.0.11 T120-B — also drives the HUD duration counter. Done here (not
## in a dedicated tick) because _process is already firing every frame
## anyway; one branch is cheaper than a second autoload listener. We
## freeze the accumulator on pause AND on battle-end so the final
## reading matches the result panel's duration_ms field.
func _process(delta: float) -> void:
	# v0.0.11 T120-B — battle elapsed time. Frozen when battle is over
	# OR when TimeManager reports paused. We deliberately ignore
	# get_speed() so 4× battles still tick at real wall-clock pace —
	# else the player would think a 30-second fight took 7 seconds.
	var paused: bool = false
	if TimeManager != null and TimeManager.has_method("is_paused"):
		paused = TimeManager.is_paused()
	var frozen: bool = (not _battle_active) or paused
	_elapsed_battle_s = BattleHudTopBar.tick_elapsed(_elapsed_battle_s, delta, frozen)
	if _duration_label != null:
		_duration_label.text = BattleHudTopBar.format_duration_mmss(_elapsed_battle_s)

	if _camera == null:
		return
	if _camera_target == null or not is_instance_valid(_camera_target) \
			or not _camera_target.is_alive():
		_pick_camera_target()
	if _camera_target != null:
		_camera.global_position = _camera_target.global_position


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

func _on_unit_died(unit: Node, killer: Node) -> void:
	if not _battle_active:
		return
	if unit not in _friendly_units and unit not in _enemy_units:
		return  # Not our unit.

	# v0.0.9 T122 — tally kills + deaths by faction. We use array
	# membership rather than the killer arg because (a) some deaths are
	# self-inflicted (e.g. siege misfire — none today, but planned) and
	# (b) we already have authoritative faction lists. Counting the
	# victim's side keeps the math simple.
	if unit in _enemy_units:
		_friendly_kills += 1
	elif unit in _friendly_units:
		_friendly_deaths += 1

	# v0.0.14 T122-C — credit the killer in per-unit stats. The killer
	# arg can be null (status-effect kill, OOB death, etc.) — skip in
	# that case; credit goes to no one (the global _friendly_kills
	# counter still ticks). It can also be a non-unit (siege, dot
	# source) but BattleMvpScorer only ever filters by faction so
	# stray entries are harmless; we still gate to known units to
	# avoid polluting the dict.
	if killer != null and is_instance_valid(killer):
		var killer_key: String = str(killer.get_instance_id())
		if _per_unit_stats.has(killer_key):
			_per_unit_stats[killer_key]["kills"] = int(
				_per_unit_stats[killer_key].get("kills", 0)
			) + 1
	# Mark victim dead in per-unit stats so the alive-tank bonus
	# correctly fails to apply to corpses.
	var victim_key: String = str(unit.get_instance_id())
	if _per_unit_stats.has(victim_key):
		_per_unit_stats[victim_key]["alive"] = false

	print("[BattleScene] Unit died: %s" % unit)
	_update_hud()

	# Re-target survivors.
	_assign_initial_targets()

	# Check victory/defeat.
	if _count_alive(_enemy_units) == 0:
		_finish_battle("victory")
	elif _count_alive(_friendly_units) == 0:
		_finish_battle("defeat")


# v0.0.9 T122 — accumulate damage by faction direction. Only counts
# damage events while the battle is active so post-battle cleanup
# corpse fades / final hits don't pollute the figures.
#
# v0.0.14 T122-C — also credit the source's per-unit dmg_dealt and the
# victim's per-unit dmg_taken. Keep the global accumulators (used by
# the dual-stat grid) intact in parallel so the v0.0.12 panel layout
# doesn't see any data drift.
func _on_unit_damaged(unit: Node, amount: int, source: Node) -> void:
	if not _battle_active:
		return
	if amount <= 0:
		return  # Defensive: shouldn't happen, but UnitBase clamps to ≥0.
	if unit in _enemy_units:
		_dmg_dealt_to_enemy += amount
	elif unit in _friendly_units:
		_dmg_taken_by_friendly += amount

	# Per-unit dmg_taken for the victim (who we KNOW is one of our units
	# from the array-membership check above; if not, fall through silently).
	var victim_key: String = str(unit.get_instance_id())
	if _per_unit_stats.has(victim_key):
		_per_unit_stats[victim_key]["dmg_taken"] = int(
			_per_unit_stats[victim_key].get("dmg_taken", 0)
		) + amount
	# Per-unit dmg_dealt for the source — guard for null/freed
	# (long-range projectile + source died first, e.g.).
	if source != null and is_instance_valid(source):
		var source_key: String = str(source.get_instance_id())
		if _per_unit_stats.has(source_key):
			_per_unit_stats[source_key]["dmg_dealt"] = int(
				_per_unit_stats[source_key].get("dmg_dealt", 0)
			) + amount


## v0.0.14 T122-C — initialise a fresh per-unit stats entry. Called
## right after a successful spawn so the MVP picker sees every unit
## even if no damage events fire for them.
##
## We snapshot identity (unit_id, display_name, race) up-front rather
## than reading the unit live at end-of-battle because the unit may be
## queue_free'd by then (4-stage corpse fade); display_name in
## particular comes from data resource which can outlive the unit.
func _init_per_unit_stats(unit: UnitBase, faction: GameEnums.Faction) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	var key: String = str(unit.get_instance_id())
	var data := unit.data
	var unit_id: String = ""
	var display_name: String = "Unit"
	var race_idx: int = 0
	if data != null:
		unit_id = String(data.unit_id)
		display_name = data.display_name if data.display_name != "" else unit_id
		race_idx = int(data.race)
	_per_unit_stats[key] = {
		"instance_id": key,
		"unit_id": unit_id,
		"display_name": display_name,
		"race": race_idx,
		"faction": int(faction),
		"kills": 0,
		"dmg_dealt": 0,
		"dmg_taken": 0,
		"alive": true,
	}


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

	# v0.0.9 T122 — extended stats payload feeds the result panel. All
	# fields are best-effort: accumulators only count events that fired
	# while _battle_active was true, so a battle that ends on the very
	# first hit still reports sensible non-NaN numbers.
	#
	# v0.0.11 T120-B — duration_ms now sources from the _elapsed_battle_s
	# accumulator (which respects pause + battle-end freeze) instead of
	# raw wall-clock delta. This makes the result panel's duration
	# reading match exactly what the HUD timer was showing the moment
	# the fight ended — previously a 30 s fight that included a 10 s
	# pause would show "00:30" on the HUD but report 40 000 ms in the
	# result panel.
	var duration_ms: int = max(0, int(round(_elapsed_battle_s * 1000.0)))
	# v0.0.14 T122-C — sync per-unit alive flags from authoritative
	# unit refs before scoring. Death events update the flag eagerly,
	# but a unit that's still alive at end-of-battle never had its
	# entry touched by _on_unit_died, so the flag is stale-true. Walk
	# the friendly list and clear alive on any unit that's been
	# queue_free'd or self-reports !is_alive(). Enemy entries don't
	# need this sync because the MVP picker only considers friendlies.
	for u in _friendly_units:
		var key: String = str(u.get_instance_id()) if (u != null and is_instance_valid(u)) else ""
		if key != "" and _per_unit_stats.has(key):
			_per_unit_stats[key]["alive"] = is_instance_valid(u) and u.is_alive()
	# Pick the friendly MVP. Empty dict if nobody contributed
	# (BattleResultPanel hides the MVP row in that case).
	var mvp: Dictionary = BattleMvpScorer.pick_mvp(
		_per_unit_stats, GameEnums.Faction.FRIENDLY
	)
	var stats := {
		"battle_id": _battle_id,
		"friendly_alive": _count_alive(_friendly_units),
		"enemy_alive": _count_alive(_enemy_units),
		"friendly_total": _friendly_units.size(),
		"enemy_total": _enemy_units.size(),
		"friendly_kills": _friendly_kills,
		"friendly_deaths": _friendly_deaths,
		"dmg_dealt_to_enemy": _dmg_dealt_to_enemy,
		"dmg_taken_by_friendly": _dmg_taken_by_friendly,
		"duration_ms": duration_ms,
		"mvp": mvp,
	}
	EventBus.battle_ended.emit(_battle_id, result, stats)

	print("[BattleScene] Battle ended: %s | %s" % [result, stats])

	# v0.0.11 T120-B — refresh the HUD so StatusLabel transitions from
	# FIGHTING → VICTORY/DEFEAT. Pre-existing v0.0.9 latent bug: the
	# last unit_died fired _update_hud() while _battle_active was still
	# true (StatusLabel stayed "FIGHTING"), then we set _battle_active
	# = false here without ever refreshing again. Visible in screenshots
	# at battle_end_*_steady — top-bar still read FIGHTING under the
	# VICTORY result panel. Fix it here, in the same commit, since the
	# new top-bar work touched _update_hud anyway.
	_update_hud()

	# Result panel auto-shows because it subscribes to battle_ended in
	# its own _ready. We don't drive it directly here so the same path
	# works for tests that emit synthetic battle_ended without a
	# BattleScene around them.


# ─── HUD ─────────────────────────────────────────────────────────────────────

func _update_hud() -> void:
	var f_alive: int = _count_alive(_friendly_units)
	var e_alive: int = _count_alive(_enemy_units)
	_friendly_count_label.text = "🟦 %d/%d" % [f_alive, _friendly_units.size()]
	_enemy_count_label.text = "🟥 %d/%d" % [e_alive, _enemy_units.size()]
	# v0.0.11 T120-B — refresh kill counter on every HUD update (which is
	# every death event + battle start/end). Don't touch the duration
	# label here — that one ticks every frame in _process, so writing it
	# from _update_hud would race against the _process write at the
	# exact frame a kill happens.
	if _kills_label != null:
		_kills_label.text = BattleHudTopBar.build_kill_text(_friendly_kills, _friendly_deaths)
	if _battle_active:
		_status_label.text = "FIGHTING"
		_status_label.modulate = Color(0.95, 0.85, 0.10)
	else:
		_status_label.text = _result.to_upper()
		_status_label.modulate = Color(0.20, 0.85, 0.30) if _result == "victory" else Color(0.95, 0.30, 0.30)
	# v0.0.13 T120-D — also nudge the speed label so it stays consistent
	# with HUD-wide refreshes (e.g. on battle end). The signal-driven
	# path already covers live changes from TimeManager; this catches the
	# corner case where the panel rebuilds without TimeManager state
	# changing (Restart pressed → scene reloads → fresh BattleScene
	# starts at 1× because TimeManager.reset() ran in _exit_tree).
	_refresh_speed_label()


## v0.0.13 T120-D — repaint the SpeedLabel from current TimeManager state.
##
## Reads TimeManager.get_speed() + is_paused() (autoload) and pushes the
## resulting display string + color into _speed_label. Centralised here
## so signal callbacks, _update_hud, and the initial paint in _ready all
## share one code path.
##
## The TimeManager autoload is technically optional in unit-test fixtures
## (a bare BattleScene instance won't have a /root/TimeManager unless the
## autoload is wired). Guard with get_node_or_null + has_method so the
## label gracefully no-ops in that case rather than crashing.
func _refresh_speed_label() -> void:
	if _speed_label == null:
		return
	var speed: float = 1.0
	var paused: bool = false
	var tm: Node = get_node_or_null("/root/TimeManager")
	if tm != null:
		if tm.has_method("get_speed"):
			speed = tm.get_speed()
		if tm.has_method("is_paused"):
			paused = tm.is_paused()
	_speed_label.text = BattleHudTopBar.build_speed_text(speed, paused)
	_speed_label.add_theme_color_override(
		"font_color", BattleHudTopBar.classify_speed_color(speed, paused)
	)


## EventBus.battle_speed_changed callback (signal carries the new speed
## as a float). We ignore the payload and re-read TimeManager — see
## _refresh_speed_label rationale.
func _on_speed_changed(_new_speed: float) -> void:
	_refresh_speed_label()


## EventBus.battle_paused / battle_resumed callback (no signal payload).
func _on_speed_or_pause_changed() -> void:
	_refresh_speed_label()


# ─── UI Callbacks ────────────────────────────────────────────────────────────

func _on_back_to_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


func _on_restart_pressed() -> void:
	get_tree().reload_current_scene()
