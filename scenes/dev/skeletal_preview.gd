extends Node2D
##
## v0.0.7 — Interactive skeletal-rig preview tool.
##
## Lists every unit that has a Phase-3 atlas (auto-discovered by walking
## res://art/units_skeletal/<race>/<unit_id>/atlas.json) on a left panel
## and every animation declared in the rig (base + per-unit overrides)
## on a right panel. Centre stage shows the rig live, with on-screen
## status overlay (current unit / animation / time / loop / scale).
##
## ── Controls ───────────────────────────────────────────────────────────────
##   Click a unit on the LEFT panel  → switch to that unit (atlas reload)
##   Click an anim on the RIGHT panel → play that animation
##   Up / Down arrows                 → cycle units
##   Left / Right arrows              → cycle animations
##   R                                → restart current animation
##   Space                            → pause/resume
##   F                                → toggle facing flip (mirror x)
##   D                                → toggle debug bone dots
##   1-4 (number row)                 → snap to canonical animations
##                                      (idle / walk / attack / death)
##   ESC                              → quit
##
## Run with:
##   godot --path . scenes/dev/skeletal_preview.tscn
## or
##   godot --path . --script tools/visual_qa/preview_skeletal.gd
##   (the wrapper script just opens this scene; either works.)
##
## Why a dedicated tool? Reviewing 6 units × 4 anims = 24 motions on
## still-frame screenshots is slow, low-fidelity, and hides timing
## bugs. A live preview lets the validator scrub through tweens and
## immediately catch e.g. "the priest's healing cast looks like a
## sword swing" without booting BattleScene combat.

const RIG_SCRIPT := preload("res://scripts/units/skeletal_unit_rig.gd")

# ── Discovery ──────────────────────────────────────────────────────────────
# Roots we walk to discover unit atlases. Keep this open so adding orcs
# or undead later just drops into place.
const ATLAS_ROOT := "res://art/units_skeletal"

# Race -> rig.json fallback. New races register here when they ship
# their first atlas. Mirrors UnitBase._try_setup_skeletal in
# scripts/units/unit_base.gd so behaviour stays consistent with
# BattleScene.
const RIG_BY_RACE := {
	"human": "res://data/rigs/human_v2.json",
}


# Per-unit rig path lookup (mirrors UnitBase logic). If a file exists
# at res://data/rigs/<unit_id>.json, prefer that over the race default.
# This is how non-humanoids (catapult, gryphon, ...) opt out of the
# shared skeleton.
func _resolve_rig_path(race: String, unit_id: String) -> String:
	var per_unit := "res://data/rigs/%s.json" % unit_id
	if FileAccess.file_exists(per_unit):
		return per_unit
	return RIG_BY_RACE.get(race, "")

# ── Layout constants ──────────────────────────────────────────────────────
const PANEL_WIDTH := 260
const PANEL_BG := Color(0.10, 0.12, 0.16, 0.92)
const PANEL_BG_HOVER := Color(0.18, 0.22, 0.28, 1.0)
const PANEL_BG_ACTIVE := Color(0.30, 0.45, 0.65, 1.0)
const ROW_HEIGHT := 36

# Stage where the rig lives. Holder is positioned at (centre_x, ground_y)
# and scaled up to make tiny 3-headed chibis legible at 1080p.
const STAGE_SCALE := 4.0

# ── Internal state ────────────────────────────────────────────────────────
var _viewport_size: Vector2
var _units: Array = []        # [{race, unit_id, atlas_json_path}]
var _current_idx: int = 0
var _current_anim: StringName = &"idle"
var _facing_sign: float = 1.0    # +1 default; -1 = flipped
var _paused := false
var _show_debug_dots := false

# Available animations for the currently-loaded rig (after merging
# unit_overrides). Refreshed on every unit switch.
var _anim_names: Array[StringName] = []

# Children populated in _ready().
var _bg: ColorRect
var _stage: Node2D
var _holder: Node2D
var _rig: Node2D = null   # SkeletalUnitRig instance
var _ground: Line2D
var _unit_panel: VBoxContainer
var _anim_panel: VBoxContainer
var _status_label: Label
var _hint_label: Label
var _hover_unit: int = -1


func _ready() -> void:
	_viewport_size = get_viewport().get_visible_rect().size
	_units = _discover_units()
	if _units.is_empty():
		push_error("[SkeletalPreview] no atlases found under %s" % ATLAS_ROOT)
		_units = [{"race": "human", "unit_id": "h1_squire",
				   "atlas_json_path": ""}]

	_build_ui()
	_load_unit(0)
	_play(&"idle")


func _process(_delta: float) -> void:
	_refresh_status_label()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k: InputEventKey = event
		match k.keycode:
			KEY_ESCAPE:
				get_tree().quit()
			KEY_UP:
				_load_unit((_current_idx - 1 + _units.size()) % _units.size())
				_play(_current_anim)
			KEY_DOWN:
				_load_unit((_current_idx + 1) % _units.size())
				_play(_current_anim)
			KEY_LEFT:
				_cycle_anim(-1)
			KEY_RIGHT:
				_cycle_anim(+1)
			KEY_R:
				_play(_current_anim)
			KEY_SPACE:
				_paused = not _paused
				if _rig != null:
					if _paused:
						_rig.call("stop")
					else:
						_rig.call("play", _current_anim)
			KEY_F:
				_facing_sign = -_facing_sign
				if _holder != null:
					_holder.scale.x = abs(_holder.scale.x) * _facing_sign
			KEY_D:
				_show_debug_dots = not _show_debug_dots
				if _rig != null:
					_rig.set("debug_draw", _show_debug_dots)
					_rig.call("queue_redraw")
			KEY_1: _play(&"idle")
			KEY_2: _play(&"walk")
			KEY_3: _play(&"attack")
			KEY_4: _play(&"death")


# ─── Discovery ──────────────────────────────────────────────────────────

# Walk the atlas root and enumerate {race, unit_id} pairs that have a
# valid atlas.json. We deliberately do NOT require atlas_rgba.png here
# — load_rig() will warn if the texture is missing. Listing the unit
# anyway lets the validator quickly spot incomplete pipelines.
func _discover_units() -> Array:
	var found: Array = []
	var root := DirAccess.open(ATLAS_ROOT)
	if root == null:
		return found
	root.list_dir_begin()
	while true:
		var race := root.get_next()
		if race == "":
			break
		if race == "." or race == "..":
			continue
		if not root.current_is_dir():
			continue
		# Skip races without a rig fallback unless the directory might
		# contain per-unit rig overrides (handled by _resolve_rig_path
		# at load time).
		if not RIG_BY_RACE.has(race):
			# Still include — per-unit rig may exist; load_rig will
			# warn if neither the per-unit nor race default resolves.
			pass
		var race_dir := DirAccess.open(ATLAS_ROOT + "/" + race)
		if race_dir == null:
			continue
		race_dir.list_dir_begin()
		while true:
			var unit_id := race_dir.get_next()
			if unit_id == "":
				break
			if unit_id == "." or unit_id == "..":
				continue
			if not race_dir.current_is_dir():
				continue
			var atlas_json := "%s/%s/%s/atlas.json" % [ATLAS_ROOT, race, unit_id]
			if FileAccess.file_exists(atlas_json):
				found.append({"race": race,
							  "unit_id": unit_id,
							  "atlas_json_path": atlas_json})
		race_dir.list_dir_end()
	root.list_dir_end()
	# Sort by (race, unit_id) for stable listing.
	found.sort_custom(func(a, b):
		if a.race != b.race:
			return a.race < b.race
		return a.unit_id < b.unit_id)
	return found


# ─── UI construction ────────────────────────────────────────────────────

func _build_ui() -> void:
	_bg = ColorRect.new()
	_bg.color = Color(0.13, 0.15, 0.18)
	_bg.size = _viewport_size
	add_child(_bg)

	# Stage in the middle, ground line for orientation.
	var ground_y := _viewport_size.y * 0.78
	_ground = Line2D.new()
	_ground.points = PackedVector2Array([
		Vector2(PANEL_WIDTH + 20, ground_y),
		Vector2(_viewport_size.x - PANEL_WIDTH - 20, ground_y),
	])
	_ground.default_color = Color(0.45, 0.45, 0.5)
	_ground.width = 2.0
	add_child(_ground)

	_stage = Node2D.new()
	add_child(_stage)

	_holder = Node2D.new()
	_holder.position = Vector2(_viewport_size.x * 0.5, ground_y)
	_holder.scale = Vector2(STAGE_SCALE * _facing_sign, STAGE_SCALE)
	_stage.add_child(_holder)

	# Side panels (built on a CanvasLayer so they sit above the world).
	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	_unit_panel = _make_panel(
		Vector2(0, 0),
		Vector2(PANEL_WIDTH, _viewport_size.y),
		"UNITS",
	)
	ui_layer.add_child(_unit_panel)

	_anim_panel = _make_panel(
		Vector2(_viewport_size.x - PANEL_WIDTH, 0),
		Vector2(PANEL_WIDTH, _viewport_size.y),
		"ANIMATIONS",
	)
	ui_layer.add_child(_anim_panel)

	# Status + hint label.
	_status_label = Label.new()
	_status_label.position = Vector2(PANEL_WIDTH + 24, 16)
	_status_label.size = Vector2(_viewport_size.x - 2 * PANEL_WIDTH - 48, 80)
	_status_label.add_theme_color_override("font_color", Color(0.95, 0.95, 0.6))
	_status_label.add_theme_font_size_override("font_size", 24)
	_status_label.text = "(loading…)"
	ui_layer.add_child(_status_label)

	_hint_label = Label.new()
	_hint_label.position = Vector2(PANEL_WIDTH + 24, _viewport_size.y - 56)
	_hint_label.size = Vector2(_viewport_size.x - 2 * PANEL_WIDTH - 48, 40)
	_hint_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	_hint_label.add_theme_font_size_override("font_size", 18)
	_hint_label.text = (
		"[\u2191/\u2193] unit  [\u2190/\u2192] anim  [1234] idle/walk/attack/death"
		+ "   [R] restart  [Space] pause  [F] flip  [D] debug  [Esc] quit"
	)
	ui_layer.add_child(_hint_label)

	_populate_unit_panel()


func _make_panel(pos: Vector2, sz: Vector2, title: String) -> VBoxContainer:
	# Container with a background rect + title header + a body where
	# rows will be appended by populate functions.
	var root := VBoxContainer.new()
	root.position = pos
	root.size = sz
	root.add_theme_constant_override("separation", 0)
	# Background
	var bg := ColorRect.new()
	bg.color = PANEL_BG
	bg.size = sz
	bg.position = Vector2.ZERO
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)
	# Header
	var hdr := Label.new()
	hdr.text = title
	hdr.add_theme_color_override("font_color", Color(0.85, 0.85, 0.5))
	hdr.add_theme_font_size_override("font_size", 22)
	hdr.size = Vector2(sz.x, 50)
	hdr.position = Vector2(16, 12)
	root.add_child(hdr)
	# Body — VBox where rows go.
	var body := VBoxContainer.new()
	body.name = "Body"
	body.position = Vector2(0, 56)
	body.size = Vector2(sz.x, sz.y - 56)
	body.add_theme_constant_override("separation", 2)
	root.add_child(body)
	return root


func _populate_unit_panel() -> void:
	var body: VBoxContainer = _unit_panel.get_node("Body")
	for c in body.get_children():
		c.queue_free()
	for i in range(_units.size()):
		var entry: Dictionary = _units[i]
		var label := "%s / %s" % [entry.race, entry.unit_id]
		var row := _make_row(label, i == _current_idx, ROW_HEIGHT)
		row.gui_input.connect(_on_unit_clicked.bind(i, row))
		body.add_child(row)


func _populate_anim_panel() -> void:
	var body: VBoxContainer = _anim_panel.get_node("Body")
	for c in body.get_children():
		c.queue_free()
	for i in range(_anim_names.size()):
		var an: StringName = _anim_names[i]
		var row := _make_row(String(an), an == _current_anim, ROW_HEIGHT)
		row.gui_input.connect(_on_anim_clicked.bind(an, row))
		body.add_child(row)


func _make_row(text: String, is_active: bool, h: int) -> Control:
	# A simple Panel-like row: ColorRect bg + Label child. We use a
	# Control wrapper so we can intercept input via gui_input.
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(PANEL_WIDTH, h)
	ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.name = "BG"
	bg.color = PANEL_BG_ACTIVE if is_active else PANEL_BG
	bg.size = Vector2(PANEL_WIDTH, h)
	bg.position = Vector2.ZERO
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.add_child(bg)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color",
		Color(1, 1, 0.7) if is_active else Color(0.85, 0.85, 0.85))
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.position = Vector2(20, 6)
	lbl.size = Vector2(PANEL_WIDTH - 24, h - 8)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.add_child(lbl)
	# Hover effect via mouse_entered / mouse_exited.
	ctrl.mouse_entered.connect(func(): if not is_active:
		bg.color = PANEL_BG_HOVER)
	ctrl.mouse_exited.connect(func(): if not is_active:
		bg.color = PANEL_BG)
	return ctrl


func _on_unit_clicked(event: InputEvent, idx: int, _row: Control) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_load_unit(idx)
		# Try to keep playing the same animation if it still exists for
		# the new unit; otherwise fall back to idle.
		if _current_anim in _anim_names:
			_play(_current_anim)
		else:
			_play(&"idle")


func _on_anim_clicked(event: InputEvent, an: StringName, _row: Control) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_play(an)


# ─── Rig lifecycle ──────────────────────────────────────────────────────

func _load_unit(idx: int) -> void:
	_current_idx = clampi(idx, 0, _units.size() - 1)
	var entry: Dictionary = _units[_current_idx]
	# Tear down old rig.
	if _rig != null and is_instance_valid(_rig):
		_rig.queue_free()
		_rig = null

	var rig: Node2D = RIG_SCRIPT.new()
	rig.set("rig_path", _resolve_rig_path(entry.race, entry.unit_id))
	rig.set("race", entry.race)
	rig.set("unit_id", entry.unit_id)
	rig.set("auto_play_idle", false)   # we drive playback ourselves
	rig.set("debug_draw", _show_debug_dots)
	_holder.add_child(rig)
	_rig = rig

	# Build the animation list from the rig's merged _animations dict.
	# Wait one frame so load_rig() has populated everything.
	await get_tree().process_frame
	_anim_names = _animation_names_from_rig()
	if _anim_names.is_empty():
		_anim_names = [&"idle", &"walk", &"attack", &"death"]
	# Refresh both panels (active highlight follows _current_idx /
	# _current_anim).
	_populate_unit_panel()
	_populate_anim_panel()
	_paused = false


func _animation_names_from_rig() -> Array[StringName]:
	var out: Array[StringName] = []
	if _rig == null or not is_instance_valid(_rig):
		return out
	# SkeletalUnitRig keeps its merged map in `_animations` (private
	# but accessible via Object.get on GDScript instances).
	var anims: Variant = _rig.get("_animations")
	if anims is Dictionary:
		# Sort canonical first (idle/walk/attack/death), then alpha.
		var canonical := ["idle", "walk", "attack", "death"]
		var keys: Array = []
		for k in (anims as Dictionary).keys():
			keys.append(String(k))
		keys.sort_custom(func(a, b):
			var ai := canonical.find(a)
			var bi := canonical.find(b)
			if ai == -1: ai = 999
			if bi == -1: bi = 999
			if ai != bi: return ai < bi
			return a < b)
		for k in keys:
			out.append(StringName(k))
	return out


func _play(anim: StringName) -> void:
	if _rig == null or not is_instance_valid(_rig):
		return
	if not (anim in _anim_names):
		# Animation not present for this unit — fall back to idle.
		anim = &"idle"
	_current_anim = anim
	_paused = false
	_rig.call("play", anim)
	# Refresh anim panel to update active highlight.
	_populate_anim_panel()


func _cycle_anim(direction: int) -> void:
	if _anim_names.is_empty():
		return
	var idx := _anim_names.find(_current_anim)
	if idx < 0:
		idx = 0
	var n := _anim_names.size()
	idx = (idx + direction + n) % n
	_play(_anim_names[idx])


# ─── HUD ────────────────────────────────────────────────────────────────

func _refresh_status_label() -> void:
	if _rig == null or not is_instance_valid(_rig):
		_status_label.text = "(no rig)"
		return
	var entry: Dictionary = _units[_current_idx]
	var t: float = float(_rig.get("_anim_time"))
	var anim_data: Dictionary = (_rig.get("_animations") as Dictionary).get(
		String(_current_anim), {})
	var dur: float = float(anim_data.get("duration", 0.0))
	var loop: bool = bool(anim_data.get("loop", false))
	var playing: bool = bool(_rig.call("is_playing"))
	var facing := "→" if _facing_sign > 0 else "←"
	_status_label.text = "%s / %s     anim=%s  t=%.2f/%.2fs  %s  %s%s" % [
		entry.race, entry.unit_id,
		String(_current_anim),
		min(t, dur), dur,
		"PLAY" if playing else ("PAUSE" if _paused else "STOP"),
		"loop  " if loop else "      ",
		facing,
	]
