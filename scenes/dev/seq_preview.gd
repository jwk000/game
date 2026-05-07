extends Node2D
##
## v0.0.8.1 — Sequence-frame atlas preview tool with state-machine
## visualization.
##
## Walks `art/units_seq/<race>/<unit_id>/atlas.json` and lists every
## unit that has a baked sequence-frame atlas on a left-side panel.
## Right panel lists the 5 standard animations (idle / walk / attack /
## hit / die). A bottom strip lets you flip through directions
## (SE / NE / SW / NW) and toggle horizontal mirroring.
##
## A status overlay shows the rig's *internal state machine*:
##   - current state (might differ from "what you just clicked" if
##     a one-shot is finishing)
##   - queued action (set when you click a state during attack/hit)
##   - prev state (where hit-finished will bounce back to)
##
## Use this preview to verify spec §5.2's transition rules without
## needing combat: e.g. start walk, click attack, mid-attack click idle —
## you should see "queued: idle" until attack finishes, then state
## transitions to idle.
##
## ── Controls ───────────────────────────────────────────────────────────────
##   Click a unit on the LEFT panel  → switch to that unit (atlas reload)
##   Click an anim on the RIGHT panel → request that animation
##   Click a direction button (bottom)→ snap rig facing to SE/NE/SW/NW
##   Up / Down arrows                 → cycle units
##   Left / Right arrows              → cycle animations (idle/walk/attack/hit/die)
##   Q W E                            → snap to SE / NE / SW directions
##   1 2 3 4 5                        → request idle / walk / attack / hit / die
##   F                                → toggle flip_h (verify 8-way mirror)
##   Space                            → pause / resume current animation
##   [ / ]                            → step ±1 frame (when paused)
##   D                                → toggle debug bbox draw
##   ESC                              → quit
##
## Run with:
##   godot --path . scenes/dev/seq_preview.tscn
##
## Or via launcher:
##   tools/visual_qa/preview_seq.sh

const RIG_SCRIPT := preload("res://scripts/units/seq_atlas_unit_rig.gd")

const ATLAS_ROOT := "res://art/units_seq"

const PANEL_WIDTH := 260
const PANEL_BG := Color(0.10, 0.12, 0.16, 0.92)
const PANEL_BG_HOVER := Color(0.18, 0.22, 0.28, 1.0)
const PANEL_BG_ACTIVE := Color(0.30, 0.45, 0.65, 1.0)
const ROW_HEIGHT := 36

# Centre stage zoom: cells are 128 px so 4× makes the figure ~512 px tall,
# legible at 1080 p but leaves room for the side panels.
const STAGE_SCALE := 4.0

# Direction button strip layout (bottom of stage)
const DIR_BTN_W := 80
const DIR_BTN_H := 36
const DIR_BTN_GAP := 8
const DIRS_LIST := ["se", "ne", "sw", "nw"]
const DIR_LABEL := {"se": "SE ↘", "ne": "NE ↗", "sw": "SW ↙", "nw": "NW ↖"}
# Approximate facing angle (deg) per stored direction so the rig's
# `set_facing_vec` lands cleanly on each. SE = 45° (right + down).
const DIR_ANGLE_DEG := {"se": 45.0, "ne": -45.0, "sw": 135.0, "nw": -135.0}


# ── Internal state ────────────────────────────────────────────────────────
var _viewport_size: Vector2
var _units: Array = []        # [{race, unit_id, atlas_json_path}]
var _current_idx: int = 0
var _current_anim: StringName = &"idle"
var _current_dir: String = "se"
var _flip_h_override: bool = false   # F key toggle (independent of dir)
var _paused := false
var _show_debug := false

var _anim_names: Array[StringName] = []

# Children
var _bg: ColorRect
var _stage: Node2D
var _holder: Node2D
var _rig: Node2D = null   # SeqAtlasUnitRig instance
var _ground: Line2D
var _unit_panel: VBoxContainer
var _anim_panel: VBoxContainer
var _dir_button_row: HBoxContainer
var _status_label: Label
var _hint_label: Label


func _ready() -> void:
	_viewport_size = get_viewport().get_visible_rect().size
	_units = _discover_units()
	if _units.is_empty():
		push_warning(("[SeqPreview] no atlases under %s — generate first via "
			+ "tools/art/gen_unit_sequence_atlas.py") % ATLAS_ROOT)

	_build_ui()
	if not _units.is_empty():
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
				if _units.size() > 0:
					_load_unit((_current_idx - 1 + _units.size()) % _units.size())
					_play(_current_anim)
			KEY_DOWN:
				if _units.size() > 0:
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
				_flip_h_override = not _flip_h_override
				if _rig != null:
					_rig.call("set_facing_left", _flip_h_override)
			KEY_D:
				_show_debug = not _show_debug
				if _rig != null:
					_rig.set("debug_draw", _show_debug)
					_rig.call("queue_redraw")
			KEY_Q: _set_dir("se")
			KEY_W: _set_dir("ne")
			KEY_E: _set_dir("sw")
			KEY_BRACKETRIGHT: _step_frame(+1)
			KEY_BRACKETLEFT:  _step_frame(-1)
			KEY_1: _play(&"idle")
			KEY_2: _play(&"walk")
			KEY_3: _play(&"attack")
			KEY_4: _play(&"hit")
			KEY_5: _play(&"die")


func _step_frame(dir: int) -> void:
	if _rig == null:
		return
	if not _paused:
		_paused = true
		_rig.call("stop")
	# Bump the rig's _frame_idx by `dir` (clamped) and re-apply.
	# We use the rig's *internal* state, not _current_anim — they can
	# differ when an action is queued (clicked attack while in walk:
	# _current_anim="attack" but _state="walk" until walk ends).
	var rig_state_v: Variant = _rig.get("_state")
	var rig_state: String = String(rig_state_v) if rig_state_v != null \
		else String(_current_anim)
	var idx_v: Variant = _rig.get("_frame_idx")
	if typeof(idx_v) != TYPE_INT:
		return
	var idx: int = int(idx_v)
	var anims: Variant = _rig.get("_animations")
	if typeof(anims) != TYPE_DICTIONARY:
		return
	var anim: Dictionary = (anims as Dictionary).get(rig_state, {})
	var per_dir: Dictionary = anim.get("frames", {})
	var arr: Array = per_dir.get(_current_dir, [])
	if arr.is_empty():
		return
	idx = clampi(idx + dir, 0, arr.size() - 1)
	_rig.set("_frame_idx", idx)
	if _rig.has_method("_apply_frame"):
		_rig.call("_apply_frame")


# ─── Discovery ──────────────────────────────────────────────────────────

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
		# Skip the run-summary log dir.
		if race == "_logs":
			continue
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
	found.sort_custom(func(a, b):
		if a.race != b.race:
			return a.race < b.race
		return a.unit_id < b.unit_id)
	return found


# ─── UI ─────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	_bg = ColorRect.new()
	_bg.color = Color(0.13, 0.15, 0.18)
	_bg.size = _viewport_size
	add_child(_bg)

	# Ground line + stage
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
	_holder.scale = Vector2(STAGE_SCALE, STAGE_SCALE)
	_stage.add_child(_holder)

	# UI canvas
	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	_unit_panel = _make_panel(
		Vector2(0, 0), Vector2(PANEL_WIDTH, _viewport_size.y), "UNITS")
	ui_layer.add_child(_unit_panel)

	_anim_panel = _make_panel(
		Vector2(_viewport_size.x - PANEL_WIDTH, 0),
		Vector2(PANEL_WIDTH, _viewport_size.y), "ANIMATIONS")
	ui_layer.add_child(_anim_panel)

	_status_label = Label.new()
	_status_label.position = Vector2(PANEL_WIDTH + 24, 16)
	_status_label.size = Vector2(_viewport_size.x - 2 * PANEL_WIDTH - 48, 100)
	_status_label.add_theme_color_override("font_color", Color(0.95, 0.95, 0.6))
	_status_label.add_theme_font_size_override("font_size", 22)
	_status_label.text = "(loading…)"
	ui_layer.add_child(_status_label)

	# Direction button strip — bottom of stage
	_dir_button_row = HBoxContainer.new()
	_dir_button_row.position = Vector2(
		(_viewport_size.x - 4 * DIR_BTN_W - 3 * DIR_BTN_GAP) * 0.5,
		_viewport_size.y - 110)
	_dir_button_row.add_theme_constant_override("separation", DIR_BTN_GAP)
	for d in DIRS_LIST:
		var btn := Button.new()
		btn.text = DIR_LABEL[d]
		btn.custom_minimum_size = Vector2(DIR_BTN_W, DIR_BTN_H)
		btn.add_theme_font_size_override("font_size", 16)
		btn.pressed.connect(_set_dir.bind(d))
		_dir_button_row.add_child(btn)
	ui_layer.add_child(_dir_button_row)

	_hint_label = Label.new()
	_hint_label.position = Vector2(PANEL_WIDTH + 24, _viewport_size.y - 56)
	_hint_label.size = Vector2(_viewport_size.x - 2 * PANEL_WIDTH - 48, 40)
	_hint_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	_hint_label.add_theme_font_size_override("font_size", 16)
	_hint_label.text = (
		"[\u2191/\u2193] unit  [\u2190/\u2192] anim  "
		+ "[12345] idle/walk/attack/hit/die  "
		+ "[QWE/dir-btn] dir SE/NE/SW   [F] flip   [Space] pause   "
		+ "[\\[ \\]] step frame   [R] restart   [D] debug   [Esc] quit"
	)
	ui_layer.add_child(_hint_label)

	_populate_unit_panel()


func _make_panel(pos: Vector2, sz: Vector2, title: String) -> VBoxContainer:
	var root := VBoxContainer.new()
	root.position = pos
	root.size = sz
	root.add_theme_constant_override("separation", 0)
	var bg := ColorRect.new()
	bg.color = PANEL_BG
	bg.size = sz
	bg.position = Vector2.ZERO
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)
	var hdr := Label.new()
	hdr.text = title
	hdr.add_theme_color_override("font_color", Color(0.85, 0.85, 0.5))
	hdr.add_theme_font_size_override("font_size", 22)
	hdr.size = Vector2(sz.x, 50)
	hdr.position = Vector2(16, 12)
	root.add_child(hdr)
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
	if _units.is_empty():
		var lbl := Label.new()
		lbl.text = "  (no atlases)"
		lbl.add_theme_color_override("font_color", Color(0.8, 0.4, 0.4))
		lbl.position = Vector2(8, 0)
		body.add_child(lbl)
		return
	for i in range(_units.size()):
		var entry: Dictionary = _units[i]
		var row := _make_row("%s / %s" % [entry.race, entry.unit_id],
			i == _current_idx, ROW_HEIGHT)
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
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(PANEL_WIDTH, h)
	ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.name = "BG"
	bg.color = PANEL_BG_ACTIVE if is_active else PANEL_BG
	bg.size = Vector2(PANEL_WIDTH, h)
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
	ctrl.mouse_entered.connect(func(): if not is_active:
		bg.color = PANEL_BG_HOVER)
	ctrl.mouse_exited.connect(func(): if not is_active:
		bg.color = PANEL_BG)
	return ctrl


func _on_unit_clicked(event: InputEvent, idx: int, _row: Control) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		_load_unit(idx)
		if _current_anim in _anim_names:
			_play(_current_anim)
		else:
			_play(&"idle")


func _on_anim_clicked(event: InputEvent, an: StringName, _row: Control) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		_play(an)


# ─── Rig lifecycle ──────────────────────────────────────────────────────

func _load_unit(idx: int) -> void:
	if _units.is_empty():
		return
	_current_idx = clampi(idx, 0, _units.size() - 1)
	var entry: Dictionary = _units[_current_idx]
	if _rig != null and is_instance_valid(_rig):
		_rig.queue_free()
		_rig = null

	var rig: Node2D = RIG_SCRIPT.new()
	rig.set("atlas_json_path", entry.atlas_json_path)
	rig.set("auto_play_idle", false)
	rig.set("debug_draw", _show_debug)
	_holder.add_child(rig)
	_rig = rig

	# Wait for atlas load to complete.
	await get_tree().process_frame
	_anim_names = _animation_names_from_rig()
	if _anim_names.is_empty():
		_anim_names = [&"idle", &"walk", &"attack", &"hit", &"die"]
	_populate_unit_panel()
	_populate_anim_panel()
	_paused = false
	# Apply current dir + flip override
	_set_dir(_current_dir)
	if _flip_h_override:
		_rig.call("set_facing_left", true)


func _animation_names_from_rig() -> Array[StringName]:
	var out: Array[StringName] = []
	if _rig == null or not is_instance_valid(_rig):
		return out
	var anims: Variant = _rig.get("_animations")
	if anims is Dictionary:
		var canonical := ["idle", "walk", "attack", "hit", "die"]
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
		anim = &"idle"
	_current_anim = anim
	_paused = false
	_rig.call("play", anim)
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


func _set_dir(d: String) -> void:
	if not (d in DIRS_LIST):
		return
	_current_dir = d
	if _rig == null or not is_instance_valid(_rig):
		return
	# Build a facing vector that matches DIR_ANGLE_DEG[d].
	var ang_deg: float = DIR_ANGLE_DEG[d]
	var ang_rad: float = deg_to_rad(ang_deg)
	var vec := Vector2(cos(ang_rad), sin(ang_rad))
	# Reset flip override unless user pressed F manually after dir change
	# (we keep _flip_h_override sticky so "flip + change anim" works)
	_rig.call("set_facing_vec", vec)
	if _flip_h_override:
		_rig.call("set_facing_left", true)


# ─── HUD ────────────────────────────────────────────────────────────────

func _refresh_status_label() -> void:
	if _rig == null or not is_instance_valid(_rig):
		_status_label.text = "(no atlases — run gen_unit_sequence_atlas.py)"
		return
	var entry: Dictionary = _units[_current_idx]
	# Read the rig's *internal* state machine, not what the user clicked,
	# so we can show queued actions and prev_state for spec §5 verification.
	var rig_state_v: Variant = _rig.get("_state")
	var rig_state: String = String(rig_state_v) if rig_state_v != null else "?"
	var prev_state_v: Variant = _rig.get("_prev_state")
	var prev_state: String = String(prev_state_v) if prev_state_v != null else "?"
	var queued_v: Variant = _rig.get("_queued_action")
	var queued: String = String(queued_v) if queued_v != null else ""

	var anim_data_v: Variant = _rig.get("_animations")
	var anim_data: Dictionary = {}
	if anim_data_v is Dictionary:
		anim_data = (anim_data_v as Dictionary).get(rig_state, {})
	var fps: float = float(anim_data.get("fps", 10.0))
	var loop: bool = bool(anim_data.get("loop", false))
	var synthetic: bool = bool(anim_data.get("synthetic", false))
	var idx_v: Variant = _rig.get("_frame_idx")
	var idx: int = int(idx_v) if typeof(idx_v) == TYPE_INT else 0
	var per_dir: Dictionary = anim_data.get("frames", {})
	var arr: Array = per_dir.get(_current_dir, [])
	var n: int = arr.size()
	var playing: bool = bool(_rig.call("is_playing"))
	var flip_str := "  flip" if _flip_h_override else ""

	# Synthetic states (hit) don't have a frame array; show duration timer
	# instead so the user can see hit's ~0.5s duration ticking down.
	var frame_str: String
	if synthetic:
		var hit_elapsed_v: Variant = _rig.get("_hit_elapsed")
		var hit_dur_v: Variant = _rig.get("_hit_duration")
		var elapsed: float = float(hit_elapsed_v) if hit_elapsed_v != null else 0.0
		var dur: float = float(hit_dur_v) if hit_dur_v != null else 0.5
		frame_str = "synth %.2f/%.2fs" % [elapsed, dur]
	else:
		frame_str = "frame %d/%d  fps %.1f%s" % [idx, n, fps,
			"  loop" if loop else ""]

	# State-machine annotations: show queued + prev so spec §5.2 transitions
	# are debuggable at a glance.
	var sm_str: String = ""
	if queued != "":
		sm_str = "  queued=%s" % queued
	if rig_state == "hit":
		sm_str += "  bounce→%s" % prev_state

	_status_label.text = "%s / %s     state=%s  dir=%s  %s  %s%s%s" % [
		entry.race, entry.unit_id, rig_state, _current_dir.to_upper(),
		frame_str,
		"PLAY" if playing else "PAUSE",
		flip_str,
		sm_str,
	]
