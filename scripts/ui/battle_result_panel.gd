extends Control
class_name BattleResultPanel
##
## BattleResultPanel — v0.0.9 T122
##
## Full-screen battle outcome dialog. Replaces the placeholder
## "VICTORY!" / "DEFEAT" label that lived in battle_scene.tscn under
## $HUD/ResultOverlay. The new panel adds a stats grid (duration,
## survivors, casualties, kills, damage dealt, damage taken) and
## centralizes the restart / back-to-menu actions.
##
## ─── Architecture ────────────────────────────────────────────────────
## Built fully in code (no .tscn) for the same reason SpeedPanel /
## UnitInfoPanel are: easy to iterate on visuals without binary scene
## merge headaches, and easy to unit-test (instantiate, fake-emit, read
## label text).
##
## Sits inside the BattleScene HUD CanvasLayer so it renders above the
## world; full-rect anchors so the dim layer covers everything.
## Subscribes to EventBus.battle_ended directly — BattleScene only has
## to instantiate + add_child + connect the action signals.
##
## ─── Stats Dict Contract ─────────────────────────────────────────────
## Expected keys (all optional — missing keys render as "—"):
##   battle_id              : String
##   friendly_alive         : int
##   enemy_alive            : int
##   friendly_total         : int
##   enemy_total            : int
##   friendly_kills         : int          # enemies the friendly side killed
##   friendly_deaths        : int          # friendlies the enemy side killed
##   dmg_dealt_to_enemy     : int
##   dmg_taken_by_friendly  : int
##   duration_ms            : int
##
## Anything else in the dict is ignored (forward compatibility).
##
## v0.0.12 T122-B — value strings now show both factions on a single
## row separated by " · " (mid-dot). Layout:
##   <label>      Allies-value · Enemies-value
## Duration is the only single-value row (battle time is faction-
## agnostic). The header row at the top of the grid labels the two
## value columns so players can tell which number is which.
##
## v0.0.14 T122-C — appended "MVP" row below the stats grid showing
## the most-contributing friendly unit's avatar + name + (K/D/T)
## micro-stats. Stats payload may include a "mvp" Dictionary (the one
## BattleMvpScorer.pick_mvp returns, or {} when no candidate).
## Empty MVP → entire row hides (no badge, no spacer cost).
##
## ─── Signals ─────────────────────────────────────────────────────────
## restart_pressed → BattleScene reloads the scene
## back_pressed    → BattleScene returns to main menu
## (We do NOT call get_tree() ourselves so unit tests can run without a
## real SceneTree.change_scene_to_file path.)

signal restart_pressed()
signal back_pressed()

# ─── Layout Constants ────────────────────────────────────────────────
const PANEL_WIDTH: float = 560.0
const PANEL_HEIGHT: float = 520.0
const TITLE_FONT_SIZE: int = 96
const STAT_LABEL_FONT_SIZE: int = 26
const STAT_VALUE_FONT_SIZE: int = 26
const BUTTON_FONT_SIZE: int = 30
const BUTTON_MIN_SIZE: Vector2 = Vector2(220, 72)
const FADE_TIME: float = 0.20

# ─── Color Palette ───────────────────────────────────────────────────
const COLOR_DIM: Color = Color(0, 0, 0, 0.70)
const COLOR_PANEL_BG: Color = Color(0.12, 0.14, 0.18, 0.96)
const COLOR_PANEL_BORDER: Color = Color(0.40, 0.45, 0.55, 1.0)
const COLOR_VICTORY: Color = Color(0.30, 0.85, 0.30)
const COLOR_DEFEAT: Color = Color(0.95, 0.30, 0.30)
const COLOR_STAT_LABEL: Color = Color(0.70, 0.74, 0.80)
const COLOR_STAT_VALUE: Color = Color(0.96, 0.96, 0.98)
const COLOR_BUTTON_BG: Color = Color(0.22, 0.26, 0.32, 1.0)
const COLOR_BUTTON_HOVER: Color = Color(0.30, 0.36, 0.44, 1.0)

# ─── Node Refs (built in _ready) ─────────────────────────────────────
var _dim_layer: ColorRect = null
var _panel: PanelContainer = null
var _title_label: Label = null
var _stats_grid: GridContainer = null
var _restart_button: Button = null
var _back_button: Button = null
# v0.0.14 T122-C — MVP badge row (avatar + name + K/D/T microline).
# Sits between the stats grid and the action buttons; visibility flips
# based on whether stats["mvp"] is a non-empty dict.
var _mvp_row: HBoxContainer = null
var _mvp_avatar: TextureRect = null
var _mvp_name_label: Label = null
var _mvp_microline_label: Label = null

# ─── State ───────────────────────────────────────────────────────────
var _shown: bool = false
var _last_stats: Dictionary = {}
var _last_result: String = ""


func _ready() -> void:
	# Anchor full-rect so we cover the whole HUD.
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	# Default hidden + non-blocking until shown.
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_build_ui()

	# Subscribe to battle_ended so we surface automatically.
	if Engine.has_singleton("EventBus") or has_node("/root/EventBus"):
		var bus := get_node_or_null("/root/EventBus")
		if bus != null and bus.has_signal("battle_ended"):
			bus.battle_ended.connect(_on_battle_ended)


func _exit_tree() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("battle_ended"):
		if bus.battle_ended.is_connected(_on_battle_ended):
			bus.battle_ended.disconnect(_on_battle_ended)


# ─── UI Construction ─────────────────────────────────────────────────

func _build_ui() -> void:
	# Dim background — eats clicks so players can't accidentally pause-
	# pan-zoom the world while the result is up.
	_dim_layer = ColorRect.new()
	_dim_layer.name = "Dim"
	_dim_layer.color = COLOR_DIM
	_dim_layer.anchor_left = 0.0
	_dim_layer.anchor_top = 0.0
	_dim_layer.anchor_right = 1.0
	_dim_layer.anchor_bottom = 1.0
	_dim_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim_layer)

	# Centered panel.
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, PANEL_HEIGHT)
	_panel.anchor_left = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -PANEL_WIDTH * 0.5
	_panel.offset_top = -PANEL_HEIGHT * 0.5
	_panel.offset_right = PANEL_WIDTH * 0.5
	_panel.offset_bottom = PANEL_HEIGHT * 0.5
	var sb := StyleBoxFlat.new()
	sb.bg_color = COLOR_PANEL_BG
	sb.border_color = COLOR_PANEL_BORDER
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = 12
	sb.corner_radius_top_right = 12
	sb.corner_radius_bottom_left = 12
	sb.corner_radius_bottom_right = 12
	sb.content_margin_left = 32
	sb.content_margin_right = 32
	sb.content_margin_top = 28
	sb.content_margin_bottom = 28
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.name = "VBox"
	vbox.add_theme_constant_override("separation", 24)
	_panel.add_child(vbox)

	# Title — shows VICTORY! / DEFEAT.
	_title_label = Label.new()
	_title_label.name = "Title"
	_title_label.text = "VICTORY!"
	_title_label.add_theme_font_size_override("font_size", TITLE_FONT_SIZE)
	_title_label.add_theme_color_override("font_color", COLOR_VICTORY)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title_label)

	# Stats grid — 2 cols (label / value), populated on show.
	_stats_grid = GridContainer.new()
	_stats_grid.name = "Stats"
	_stats_grid.columns = 2
	_stats_grid.add_theme_constant_override("h_separation", 24)
	_stats_grid.add_theme_constant_override("v_separation", 8)
	_stats_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(_stats_grid)

	# v0.0.14 T122-C — MVP badge. Hidden until populated.
	_build_mvp_row(vbox)

	# Spacer.
	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.custom_minimum_size = Vector2(0, 8)
	vbox.add_child(spacer)

	# Action buttons.
	var hbox := HBoxContainer.new()
	hbox.name = "Actions"
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 24)
	vbox.add_child(hbox)

	_restart_button = _make_button("Restart", "Restart")
	_restart_button.pressed.connect(_on_restart_pressed_internal)
	hbox.add_child(_restart_button)

	_back_button = _make_button("BackToMenu", "Back to Menu")
	_back_button.pressed.connect(_on_back_pressed_internal)
	hbox.add_child(_back_button)


## v0.0.14 T122-C — build the MVP badge row scaffolding. Always
## constructs the nodes; visibility starts off (hidden until a non-
## empty mvp dict comes in). Visual layout left-to-right:
##   [60×60 avatar TextureRect] [VBox: NAME label, K · D · T microline]
const MVP_AVATAR_SIZE: Vector2 = Vector2(60, 60)
const MVP_NAME_FONT_SIZE: int = 30
const MVP_MICROLINE_FONT_SIZE: int = 22
const COLOR_MVP_NAME: Color = Color(0.96, 0.85, 0.30)        # warm gold
const COLOR_MVP_MICROLINE: Color = Color(0.78, 0.82, 0.88)   # cool gray

func _build_mvp_row(parent: VBoxContainer) -> void:
	_mvp_row = HBoxContainer.new()
	_mvp_row.name = "MvpRow"
	_mvp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_mvp_row.add_theme_constant_override("separation", 16)
	_mvp_row.visible = false
	parent.add_child(_mvp_row)

	# Avatar — TextureRect with fixed 60×60 box. We use KEEP_ASPECT_CENTERED
	# so non-square unit icons show without stretching, with transparent
	# bars on the short axis.
	_mvp_avatar = TextureRect.new()
	_mvp_avatar.name = "Avatar"
	_mvp_avatar.custom_minimum_size = MVP_AVATAR_SIZE
	_mvp_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mvp_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_mvp_row.add_child(_mvp_avatar)

	var text_box := VBoxContainer.new()
	text_box.name = "MvpText"
	text_box.add_theme_constant_override("separation", 2)
	text_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_mvp_row.add_child(text_box)

	# "MVP" tag above name to anchor the row's purpose. Same gold tone as
	# the unit name but smaller — reads as "MVP: <name>" without needing
	# a colon character.
	var tag := Label.new()
	tag.name = "MvpTag"
	tag.text = "MVP"
	tag.add_theme_font_size_override("font_size", MVP_MICROLINE_FONT_SIZE)
	tag.add_theme_color_override("font_color", COLOR_MVP_NAME)
	tag.modulate = Color(1, 1, 1, 0.85)
	text_box.add_child(tag)

	_mvp_name_label = Label.new()
	_mvp_name_label.name = "MvpName"
	_mvp_name_label.text = ""
	_mvp_name_label.add_theme_font_size_override("font_size", MVP_NAME_FONT_SIZE)
	_mvp_name_label.add_theme_color_override("font_color", COLOR_MVP_NAME)
	text_box.add_child(_mvp_name_label)

	_mvp_microline_label = Label.new()
	_mvp_microline_label.name = "MvpMicroline"
	_mvp_microline_label.text = ""
	_mvp_microline_label.add_theme_font_size_override("font_size", MVP_MICROLINE_FONT_SIZE)
	_mvp_microline_label.add_theme_color_override("font_color", COLOR_MVP_MICROLINE)
	text_box.add_child(_mvp_microline_label)


## v0.0.14 T122-C — populate / hide the MVP row from the stats payload.
## Called from show_result via _populate_stats. Empty input → row hides
## entirely (no orphan "MVP" tag with blank name showing).
func _populate_mvp_row(mvp: Dictionary) -> void:
	if _mvp_row == null:
		return
	if mvp.is_empty():
		_mvp_row.visible = false
		_mvp_name_label.text = ""
		_mvp_microline_label.text = ""
		_mvp_avatar.texture = null
		return

	var display_name: String = String(mvp.get("display_name", "Unit"))
	var kills: int = int(mvp.get("kills", 0))
	var dmg_dealt: int = int(mvp.get("dmg_dealt", 0))
	var dmg_taken: int = int(mvp.get("dmg_taken", 0))
	_mvp_name_label.text = display_name
	_mvp_microline_label.text = BattleMvpScorer.format_mvp_microline(
		kills, dmg_dealt, dmg_taken
	)
	_mvp_avatar.texture = _resolve_mvp_avatar_texture(mvp)
	_mvp_row.visible = true


## Resolve avatar Texture2D for the MVP entry. Path convention matches
## v0.0.3 sprite sheets: art/units/<race>/<unit_id>_idle_0.png. We pull
## frame 0 of the idle animation as a static portrait — the alternative
## (UnitData.icon) is unset on most units and would force a content
## sweep we're not blocking on for v0.0.14. Returns null if no resource
## resolves, in which case the avatar slot stays empty (transparent).
##
## Race index → folder name comes from GameEnums.Race.keys() to match
## the convention UnitBase + UnitSpriteLoader use elsewhere in the
## codebase.
func _resolve_mvp_avatar_texture(mvp: Dictionary) -> Texture2D:
	var unit_id: String = String(mvp.get("unit_id", ""))
	var race_idx: int = int(mvp.get("race", 0))
	if unit_id == "":
		return null
	var race_keys: Array = GameEnums.Race.keys()
	if race_idx < 0 or race_idx >= race_keys.size():
		return null
	var race_str: String = String(race_keys[race_idx]).to_lower()
	# Try the v0.0.3 idle frame layout first.
	var path: String = "res://art/units/%s/%s_idle_0.png" % [race_str, unit_id]
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	# Legacy fallback (some race folders still ship a single _idle.png).
	var fallback: String = "res://art/units/%s/%s_idle.png" % [race_str, unit_id]
	if ResourceLoader.exists(fallback):
		return load(fallback) as Texture2D
	return null


func _make_button(node_name: String, text: String) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.custom_minimum_size = BUTTON_MIN_SIZE
	b.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	# Don't let buttons swallow keyboard focus arrow keys (they'd steal
	# 1/2/3/4 from TimeManager during the result screen — but the
	# result screen isn't speed-controllable anyway, so this is mostly
	# defensive).
	b.focus_mode = Control.FOCUS_NONE
	var bg := StyleBoxFlat.new()
	bg.bg_color = COLOR_BUTTON_BG
	bg.corner_radius_top_left = 8
	bg.corner_radius_top_right = 8
	bg.corner_radius_bottom_left = 8
	bg.corner_radius_bottom_right = 8
	bg.content_margin_left = 16
	bg.content_margin_right = 16
	bg.content_margin_top = 10
	bg.content_margin_bottom = 10
	b.add_theme_stylebox_override("normal", bg)
	var hover := bg.duplicate() as StyleBoxFlat
	hover.bg_color = COLOR_BUTTON_HOVER
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	return b


# ─── Public API ──────────────────────────────────────────────────────

## Show the panel with the given outcome and stats. Idempotent — safe
## to call repeatedly with new data; the panel updates in-place.
func show_result(result: String, stats: Dictionary) -> void:
	_last_result = result
	_last_stats = stats.duplicate()
	_apply_outcome(result)
	_populate_stats(stats)
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_shown = true
	# Fade in from current modulate.
	modulate = Color(1, 1, 1, 0)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, FADE_TIME)


## Hide the panel. Used by tests; production flow doesn't hide it
## (Restart / Back trigger scene change instead).
func hide_panel() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shown = false


func is_shown() -> bool:
	return _shown


# ─── Test Helpers ────────────────────────────────────────────────────

## Returns the current title text. Tests use this to verify outcome
## label without scraping internal nodes.
func get_title_text() -> String:
	return _title_label.text if _title_label != null else ""


## Returns a snapshot of the stats currently displayed (parsed back
## from the dict given to show_result; ignores any post-show edits).
func get_displayed_stats() -> Dictionary:
	return _last_stats.duplicate()


## v0.0.14 T122-C — test inspectors for the MVP row.
##
## Returns a snapshot of what the MVP row currently displays so tests
## can assert end-to-end without traversing the scene tree:
##   {
##     "visible": bool,
##     "name": String,
##     "microline": String,
##     "has_avatar": bool,
##   }
func get_mvp_display() -> Dictionary:
	var out: Dictionary = {
		"visible": false,
		"name": "",
		"microline": "",
		"has_avatar": false,
	}
	if _mvp_row == null:
		return out
	out["visible"] = _mvp_row.visible
	if _mvp_name_label != null:
		out["name"] = _mvp_name_label.text
	if _mvp_microline_label != null:
		out["microline"] = _mvp_microline_label.text
	if _mvp_avatar != null:
		out["has_avatar"] = _mvp_avatar.texture != null
	return out


## Returns the rendered "label : value" pairs from the grid as a
## Dictionary, e.g. {"Duration": "27s", "Kills": "4", ...}. Tests
## use this to assert formatting.
func get_grid_pairs() -> Dictionary:
	var out: Dictionary = {}
	if _stats_grid == null:
		return out
	var children := _stats_grid.get_children()
	# Pairs are (label, value) consecutive.
	var i := 0
	while i + 1 < children.size():
		var lbl := children[i] as Label
		var val := children[i + 1] as Label
		if lbl != null and val != null:
			out[lbl.text] = val.text
		i += 2
	return out


# ─── Internals ───────────────────────────────────────────────────────

func _on_battle_ended(_battle_id: String, victor: String, stats: Dictionary) -> void:
	show_result(victor, stats)


func _apply_outcome(result: String) -> void:
	if result == "victory":
		_title_label.text = "VICTORY!"
		_title_label.add_theme_color_override("font_color", COLOR_VICTORY)
	else:
		_title_label.text = "DEFEAT"
		_title_label.add_theme_color_override("font_color", COLOR_DEFEAT)


func _populate_stats(stats: Dictionary) -> void:
	# Clear previous rows.
	for child in _stats_grid.get_children():
		_stats_grid.remove_child(child)
		child.queue_free()

	# v0.0.12 T122-B — header row labels the two value sub-columns.
	# We use the same _add_stat_row API so the grid still has columns=2
	# (label / value); the header value cell carries both axis labels
	# joined by the same mid-dot separator we use for the data rows
	# ("Allies · Enemies"), keeping eye-flow consistent.
	_add_stat_row("", "Allies · Enemies")

	# Build each row in display order. Format helpers below collapse
	# missing keys to "—" so partial dicts (e.g. an early-out battle)
	# don't crash the grid.
	#
	# Duration stays single-valued (battle time is faction-agnostic);
	# all other rows render dual values "<allies> · <enemies>".
	_add_stat_row("Duration", _format_duration(int(stats.get("duration_ms", -1))))
	_add_stat_row("Survivors", _format_survivors_dual(stats))
	_add_stat_row("Casualties", _format_casualties_dual(stats))
	_add_stat_row("Kills", _format_kills_dual(stats))
	_add_stat_row("Damage Dealt", _format_damage_dealt_dual(stats))
	_add_stat_row("Damage Taken", _format_damage_taken_dual(stats))

	# v0.0.14 T122-C — MVP badge below the grid. Hidden if no candidate.
	var mvp_in: Dictionary = {}
	var raw_mvp: Variant = stats.get("mvp", null)
	if raw_mvp is Dictionary:
		mvp_in = raw_mvp as Dictionary
	_populate_mvp_row(mvp_in)


func _add_stat_row(label_text: String, value_text: String) -> void:
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", STAT_LABEL_FONT_SIZE)
	lbl.add_theme_color_override("font_color", COLOR_STAT_LABEL)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_grid.add_child(lbl)

	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", STAT_VALUE_FONT_SIZE)
	val.add_theme_color_override("font_color", COLOR_STAT_VALUE)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_grid.add_child(val)


# ─── Formatters ──────────────────────────────────────────────────────

func _format_duration(ms: int) -> String:
	if ms < 0:
		return "—"
	var total_s := int(round(ms / 1000.0))
	var m := total_s / 60
	var s := total_s % 60
	if m > 0:
		return "%dm %02ds" % [m, s]
	return "%ds" % s


## v0.0.12 T122-B dual formatters — render "<allies> · <enemies>" so a
## single row carries both factions' values. Each side independently
## degrades to "—" when its source keys are missing, e.g. a partial
## dict that has friendly counts but not enemy counts will show
## "5 / 5 · —" rather than refusing to render the row.

const _DUAL_SEP: String = " · "


static func _fmt_count_pair(alive: int, total: int) -> String:
	if alive < 0 or total < 0:
		return "—"
	return "%d / %d" % [alive, total]


static func _fmt_int_or_dash(v: int) -> String:
	if v < 0:
		return "—"
	return "%d" % v


func _format_survivors_dual(stats: Dictionary) -> String:
	var f_alive: int = int(stats.get("friendly_alive", -1))
	var f_total: int = int(stats.get("friendly_total", -1))
	var e_alive: int = int(stats.get("enemy_alive", -1))
	var e_total: int = int(stats.get("enemy_total", -1))
	return _fmt_count_pair(f_alive, f_total) + _DUAL_SEP + _fmt_count_pair(e_alive, e_total)


func _format_casualties_dual(stats: Dictionary) -> String:
	# Friendly casualties = friendly_deaths / friendly_total
	# Enemy casualties    = friendly_kills / enemy_total
	#                       (the friendly side's kills ARE enemy deaths)
	var f_deaths: int = int(stats.get("friendly_deaths", -1))
	var f_total: int = int(stats.get("friendly_total", -1))
	var e_deaths: int = int(stats.get("friendly_kills", -1))
	var e_total: int = int(stats.get("enemy_total", -1))
	return _fmt_count_pair(f_deaths, f_total) + _DUAL_SEP + _fmt_count_pair(e_deaths, e_total)


func _format_kills_dual(stats: Dictionary) -> String:
	# Friendly kills = enemies the friendly side killed = friendly_kills
	# Enemy kills    = friendlies the enemy side killed = friendly_deaths
	var f_kills: int = int(stats.get("friendly_kills", -1))
	var e_kills: int = int(stats.get("friendly_deaths", -1))
	return _fmt_int_or_dash(f_kills) + _DUAL_SEP + _fmt_int_or_dash(e_kills)


func _format_damage_dealt_dual(stats: Dictionary) -> String:
	# Friendly dealt = dmg_dealt_to_enemy
	# Enemy dealt    = dmg_taken_by_friendly  (mirror — what enemies
	#                  output equals what friendlies absorbed)
	var f_dealt: int = int(stats.get("dmg_dealt_to_enemy", -1))
	var e_dealt: int = int(stats.get("dmg_taken_by_friendly", -1))
	return _fmt_int_or_dash(f_dealt) + _DUAL_SEP + _fmt_int_or_dash(e_dealt)


func _format_damage_taken_dual(stats: Dictionary) -> String:
	# Friendly taken = dmg_taken_by_friendly
	# Enemy taken    = dmg_dealt_to_enemy     (mirror of damage_dealt)
	# Yes Damage Dealt and Damage Taken are mirror rows by design —
	# they read very differently for the player ("we dealt 420 / they
	# dealt 380" vs. "we took 380 / they took 420") and keeping both
	# rows preserves the symmetric 6-stat layout from v0.0.9.
	var f_taken: int = int(stats.get("dmg_taken_by_friendly", -1))
	var e_taken: int = int(stats.get("dmg_dealt_to_enemy", -1))
	return _fmt_int_or_dash(f_taken) + _DUAL_SEP + _fmt_int_or_dash(e_taken)


# ─── Button Callbacks ────────────────────────────────────────────────

func _on_restart_pressed_internal() -> void:
	restart_pressed.emit()


func _on_back_pressed_internal() -> void:
	back_pressed.emit()
