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
## v0.0.15 T122-D — three-stage entrance animation for the MVP row:
##   delay (0.30s, while panel fade-in runs) → scale + alpha pop-in
##   (0.25s, TRANS_BACK overshoot) → tag color flash gold→white→gold
##   (0.30s). Total ~0.85s. Repeat show_result calls kill the
##   in-flight tween before starting a new one to avoid overlap. See
##   _animate_mvp_entrance for sequencing details.
##
## v0.0.16 T122-F — outcome-aware variant. The above sequence is the
## VICTORY path; defeat takes a sober alternate route:
##   delay (0.30s, same anchor) → scale 0.85→1.0 + alpha 0→1 pop-in
##   (0.40s, TRANS_QUAD no overshoot) → no flash. Tag color is
##   silver-blue at rest instead of warm gold. Total ~0.70s. The
##   outcome is read off `_last_result` so callers don't have to
##   thread it through every helper.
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
# v0.0.15 T122-D — promoted to member so the entrance flash animation
# can target it. Created in _build_mvp_row, retained for the lifetime
# of the panel.
var _mvp_tag_label: Label = null
# v0.0.15 T122-D — currently-running entrance Tween (or null when no
# animation is in flight). Kept as a member so that repeated
# show_result calls can kill the previous tween before starting a new
# one — otherwise overlapping tweens would race over modulate / scale
# and produce flicker (or worse, leave the avatar half-faded).
var _mvp_tween: Tween = null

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
	# a colon character. v0.0.15 T122-D promotes this to a member so the
	# entrance flash animation can target its modulate.
	_mvp_tag_label = Label.new()
	_mvp_tag_label.name = "MvpTag"
	_mvp_tag_label.text = "MVP"
	_mvp_tag_label.add_theme_font_size_override("font_size", MVP_MICROLINE_FONT_SIZE)
	_mvp_tag_label.add_theme_color_override("font_color", COLOR_MVP_NAME)
	_mvp_tag_label.modulate = Color(1, 1, 1, 0.85)
	text_box.add_child(_mvp_tag_label)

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
##
## v0.0.15 T122-D — kicks off the entrance animation (delayed pop-in +
## tag flash) on the populated path; kills any in-flight tween on the
## hide path so a repeat call with empty mvp can't leave the row
## stuck mid-animation.
func _populate_mvp_row(mvp: Dictionary) -> void:
	if _mvp_row == null:
		return
	# Always cancel any prior entrance tween — both paths below
	# overwrite the row contents, and we don't want a stale tween to
	# keep mutating modulate / scale after content changed.
	_kill_mvp_tween()
	if mvp.is_empty():
		_mvp_row.visible = false
		_mvp_name_label.text = ""
		_mvp_microline_label.text = ""
		_mvp_avatar.texture = null
		# Reset transient animated properties so the row is in a known
		# resting state if it's later re-populated.
		_reset_mvp_anim_props()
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
	# v0.0.16 T122-F — paint outcome-aware tag/name colors before the
	# entrance animation runs, so the very first rendered frame shows
	# the correct silver-vs-gold palette.
	_apply_outcome_palette()
	_mvp_row.visible = true
	_animate_mvp_entrance()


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


# ─── MVP Entrance Animation (v0.0.15 T122-D) ────────────────────────
##
## Three-stage entrance animation for the MVP badge:
##   Stage 0 (panel fade 0.00–0.20s): existing modulate:a 0→1 on `self`.
##                                     The MVP row is configured with
##                                     scale=(0.6,0.6) + modulate:a=0
##                                     so it stays invisible during this
##                                     stage even though the panel is
##                                     fading in around it.
##   Stage 1 (pop-in 0.30–0.55s):     row scale 0.6→1.0 + modulate:a 0→1
##                                     with TRANS_BACK + EASE_OUT for a
##                                     gentle "pop" overshoot.
##   Stage 2 (tag flash 0.55–0.85s): MVP tag modulate goes
##                                     gold → white → gold once,
##                                     punching the eye toward the
##                                     "hero moment" without disturbing
##                                     the more dignified name/microline.
##
## The pop-in overshoot is intentional and capped at TRANS_BACK's
## default ~0.10 overshoot; if it ever feels excessive we'd lean
## toward TRANS_ELASTIC + reduced amplitude rather than tightening the
## back curve, because elastic better matches the "fanfare" register
## without losing the scale settle.
##
## Animation values are exposed as constants below so unit tests can
## reason about timing without scraping internals.
const MVP_ANIM_DELAY_S: float = 0.30
const MVP_ANIM_POPIN_DURATION_S: float = 0.25
const MVP_ANIM_FLASH_DURATION_S: float = 0.30
const MVP_ANIM_POPIN_START_SCALE: Vector2 = Vector2(0.6, 0.6)
const MVP_ANIM_POPIN_END_SCALE: Vector2 = Vector2(1.0, 1.0)
const MVP_ANIM_TOTAL_S: float = MVP_ANIM_DELAY_S \
		+ MVP_ANIM_POPIN_DURATION_S + MVP_ANIM_FLASH_DURATION_S
const COLOR_MVP_FLASH_PEAK: Color = Color(1.0, 1.0, 1.0, 1.0)
const COLOR_MVP_TAG_REST: Color = Color(1, 1, 1, 0.85)

# v0.0.16 T122-F — defeat-tone constants.
##
## The defeat path keeps the same Stage 0 delay so the rhythm anchor
## ("MVP arrives 0.30s after the panel resolves") is identical between
## victory and defeat. Everything else is sober:
##   - Slower pop-in (0.40s vs. 0.25s) so the entrance doesn't feel
##     punchy.
##   - Less aggressive start scale (0.85 vs. 0.6) so there's no big
##     "bounce in" — the row eases in from already-near-full size.
##   - TRANS_QUAD instead of TRANS_BACK (no overshoot) — overshoot
##     reads as celebratory; smooth ease-out reads as resigned.
##   - No Stage 2 flash. Defeat shouldn't have spotlights.
##   - Silver-blue tag rest color (matches microline tone) instead of
##     the warm gold reserved for victory.
const MVP_ANIM_DEFEAT_POPIN_DURATION_S: float = 0.40
const MVP_ANIM_DEFEAT_POPIN_START_SCALE: Vector2 = Vector2(0.85, 0.85)
const MVP_ANIM_DEFEAT_TOTAL_S: float = MVP_ANIM_DELAY_S \
		+ MVP_ANIM_DEFEAT_POPIN_DURATION_S
## Silver-blue, slightly transparent so it sits one tier below the
## name (which uses the bright gold/silver depending on outcome). This
## particular RGB matches COLOR_MVP_MICROLINE so the tag and microline
## form a tonal pair on defeat.
const COLOR_MVP_TAG_DEFEAT_REST: Color = Color(0.78, 0.82, 0.88, 0.85)
## v0.0.16 T122-F — defeat-tone font color overrides for the tag and
## name labels. Modulate alone can only multiply the existing gold
## font_color, so to actually swap the rendered color we have to
## replace the theme color override on the labels themselves. The
## RGB values below match the rest modulate above (alpha is not
## meaningful for font_color theme overrides).
const COLOR_MVP_TAG_DEFEAT_FONT: Color = Color(0.85, 0.88, 0.93)
const COLOR_MVP_NAME_DEFEAT_FONT: Color = Color(0.88, 0.91, 0.95)


## True when the most recent show_result was for a victory outcome.
## Used by the animation pipeline to pick between the celebratory and
## sober variants. Defaults to true so panels constructed and rendered
## without ever calling show_result (defensive — shouldn't happen in
## production but matters for previewing the .tscn) keep the gold
## look players have learned to associate with the MVP row.
func _is_victory_outcome() -> bool:
	return _last_result != "defeat"


## v0.0.16 T122-F — repaint the tag + name font_color theme overrides
## to match the current outcome. Called from _populate_mvp_row before
## the entrance animation runs so the resting color is correct from
## the very first rendered frame.
##
## Why we override font_color here instead of just tinting via
## modulate: modulate is multiplicative — modulating gold (0.96, 0.85,
## 0.30) text by silver (0.78, 0.82, 0.88) yields a muddied yellow,
## not actual silver. The only way to render true silver text is to
## replace the underlying font_color, which is what theme overrides
## do directly.
func _apply_outcome_palette() -> void:
	if _mvp_tag_label != null:
		var tag_color: Color = COLOR_MVP_NAME if _is_victory_outcome() \
				else COLOR_MVP_TAG_DEFEAT_FONT
		_mvp_tag_label.add_theme_color_override("font_color", tag_color)
	if _mvp_name_label != null:
		var name_color: Color = COLOR_MVP_NAME if _is_victory_outcome() \
				else COLOR_MVP_NAME_DEFEAT_FONT
		_mvp_name_label.add_theme_color_override("font_color", name_color)


## Reset transient animation properties (modulate / scale / pivot) on
## the MVP row + tag back to their resting values. Called both before
## starting a new animation (so we always start from a clean baseline,
## even if a prior tween was killed mid-flight) and on the hide path.
##
## v0.0.16 T122-F — tag rest color is outcome-aware: gold on victory,
## silver-blue on defeat. The row's modulate / scale resting values
## are the same on both paths.
func _reset_mvp_anim_props() -> void:
	if _mvp_row != null:
		_mvp_row.scale = MVP_ANIM_POPIN_END_SCALE
		_mvp_row.modulate = Color(1, 1, 1, 1)
	if _mvp_tag_label != null:
		_mvp_tag_label.modulate = _mvp_tag_rest_color()


## Pick the tag's resting modulate based on the current outcome.
## Defeat path swaps gold for silver-blue so the row reads as a
## quiet acknowledgement rather than a coronation.
func _mvp_tag_rest_color() -> Color:
	if _is_victory_outcome():
		return COLOR_MVP_TAG_REST
	return COLOR_MVP_TAG_DEFEAT_REST


## Kill the in-flight entrance tween if one exists. Idempotent — safe
## to call when no tween is running. Tests use this to assert post-kill
## state.
func _kill_mvp_tween() -> void:
	if _mvp_tween != null and _mvp_tween.is_valid():
		_mvp_tween.kill()
	_mvp_tween = null


## Pivot the row at its center so the scale tween appears symmetric
## around the badge's visual centroid rather than scaling out from
## (0,0) of the row's local rect — which would visibly slide the
## avatar diagonally during pop-in.
func _center_mvp_pivot() -> void:
	if _mvp_row == null:
		return
	var s := _mvp_row.size
	if s == Vector2.ZERO:
		# Layout hasn't run yet — fall back to expected size from the
		# avatar dimensions. The first frame's pivot may be slightly
		# off, but by the time the pop-in tween runs (delayed 0.30s)
		# Container layout has resolved. Re-pivot in the tween's
		# "before pop-in" callback for safety.
		s = MVP_AVATAR_SIZE
	_mvp_row.pivot_offset = s * 0.5


## Drive the entrance animation. Always kills any prior tween (caller
## did the same defensively, but we double-up so this helper is safe
## to call from anywhere). Headless safe — Tween doesn't require a
## viewport, only a SceneTree, which add_child_autofree already
## provides in tests.
##
## v0.0.16 T122-F — branches on _last_result. Victory uses the
## punchy 3-stage sequence; defeat uses a sober 2-stage variant
## (slower pop-in, no overshoot, no flash). The outcome-specific
## constants are bundled at the top of the file.
func _animate_mvp_entrance() -> void:
	if _mvp_row == null or _mvp_tag_label == null:
		return
	_kill_mvp_tween()
	# Force the resting scale/modulate first, THEN snap to the start
	# of stage 1 — guarantees the row state is deterministic regardless
	# of what the previous show_result left behind.
	_reset_mvp_anim_props()
	var is_victory: bool = _is_victory_outcome()
	var start_scale: Vector2 = MVP_ANIM_POPIN_START_SCALE if is_victory \
			else MVP_ANIM_DEFEAT_POPIN_START_SCALE
	var popin_duration: float = MVP_ANIM_POPIN_DURATION_S if is_victory \
			else MVP_ANIM_DEFEAT_POPIN_DURATION_S
	_mvp_row.scale = start_scale
	_mvp_row.modulate = Color(1, 1, 1, 0.0)
	_mvp_tag_label.modulate = _mvp_tag_rest_color()
	_center_mvp_pivot()

	var tw := create_tween()
	_mvp_tween = tw
	# Stage 0 → 1 boundary: hold for the panel-fade duration, then
	# pop in the row.
	tw.tween_interval(MVP_ANIM_DELAY_S)
	if is_victory:
		# Victory pop-in: TRANS_BACK overshoot + parallel scale.
		tw.tween_property(
			_mvp_row, "modulate:a", 1.0, popin_duration
		).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(
			_mvp_row, "scale", MVP_ANIM_POPIN_END_SCALE,
			popin_duration
		).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		# Stage 2 — tag flash: gold → white halfway, then back to rest.
		# Two half-duration tweens give a clean triangle without needing
		# a custom easing curve.
		var flash_half := MVP_ANIM_FLASH_DURATION_S * 0.5
		tw.tween_property(
			_mvp_tag_label, "modulate", COLOR_MVP_FLASH_PEAK, flash_half
		).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(
			_mvp_tag_label, "modulate", COLOR_MVP_TAG_REST, flash_half
		).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	else:
		# Defeat pop-in: TRANS_QUAD smooth, no overshoot, no flash.
		tw.tween_property(
			_mvp_row, "modulate:a", 1.0, popin_duration
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(
			_mvp_row, "scale", MVP_ANIM_POPIN_END_SCALE,
			popin_duration
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		# No Stage 2. Defeat ends here — tag stays at silver rest.


## v0.0.15 T122-D test helper: jump the entrance animation to its
## final state instantly. Tests use this to assert the post-animation
## resting values without needing to advance simulated time. Safe to
## call when no tween is running (no-op in that case).
func skip_mvp_animation_to_end() -> void:
	_kill_mvp_tween()
	_reset_mvp_anim_props()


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
##
## v0.0.15 T122-D adds:
##   "is_animating": bool       # entrance tween in flight
##   "row_alpha":    float      # current modulate.a on _mvp_row
##   "row_scale":    Vector2    # current scale on _mvp_row
##   "tag_modulate": Color      # current modulate on _mvp_tag_label
##                              # (lets tests verify flash peak / rest)
##
## v0.0.16 T122-F adds:
##   "is_victory":     bool   # true when last show_result was
##                            # 'victory' (or never called); false
##                            # for explicit 'defeat'.
##   "tag_font_color": Color  # current font_color theme override on
##                            # the tag (gold for victory, silver for
##                            # defeat). This is the source of truth
##                            # for "what color does the tag actually
##                            # render as", not tag_modulate (which
##                            # only tints the font_color).
##   "name_font_color": Color # same for the unit-name label.
func get_mvp_display() -> Dictionary:
	var out: Dictionary = {
		"visible": false,
		"name": "",
		"microline": "",
		"has_avatar": false,
		"is_animating": false,
		"row_alpha": 1.0,
		"row_scale": Vector2.ONE,
		"tag_modulate": Color(1, 1, 1, 1),
		"is_victory": true,
		"tag_font_color": COLOR_MVP_NAME,
		"name_font_color": COLOR_MVP_NAME,
	}
	if _mvp_row == null:
		return out
	out["visible"] = _mvp_row.visible
	out["row_alpha"] = _mvp_row.modulate.a
	out["row_scale"] = _mvp_row.scale
	if _mvp_name_label != null:
		out["name"] = _mvp_name_label.text
		if _mvp_name_label.has_theme_color_override("font_color"):
			out["name_font_color"] = _mvp_name_label.get_theme_color("font_color")
	if _mvp_microline_label != null:
		out["microline"] = _mvp_microline_label.text
	if _mvp_avatar != null:
		out["has_avatar"] = _mvp_avatar.texture != null
	if _mvp_tag_label != null:
		out["tag_modulate"] = _mvp_tag_label.modulate
		if _mvp_tag_label.has_theme_color_override("font_color"):
			out["tag_font_color"] = _mvp_tag_label.get_theme_color("font_color")
	out["is_animating"] = _mvp_tween != null and _mvp_tween.is_valid()
	out["is_victory"] = _is_victory_outcome()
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
