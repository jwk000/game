extends Control
class_name SpeedPanel
##
## SpeedPanel — battle time-control toolbar (v0.0.8 T120).
##
## A compact 5-button toolbar:  [⏸] [0.5×] [1×] [2×] [4×]
##
## Behaviour:
##   - Tap a speed button → TimeManager.set_speed_index(i)
##   - Tap pause → TimeManager.toggle_pause()
##   - Visual highlight follows EventBus.battle_paused / .battle_resumed /
##     .battle_speed_changed, NOT direct user input. This means the keyboard
##     shortcuts (SPACE / 1-4) and any future controller binding also
##     drive the highlight automatically — UI stays in sync with model.
##
## Layout:
##   - Right-aligned, top-aligned, 16px from each edge
##   - 5 buttons in an HBoxContainer, each 76×56
##   - Total width 5×76 + 4×6 separation = 404px → comfortably fits the
##     1920px landscape canvas without overlapping the HUD/TopBar (TopBar
##     ends at offset_bottom=96, this panel sits on top of it visually
##     but to its right; alignment chosen so they don't collide on phone)
##
## NOTE: This widget owns NO state beyond cached button references.
## TimeManager is the single source of truth.

# ─── Style constants ─────────────────────────────────────────────────────────

const BTN_W: float = 76.0
const BTN_H: float = 56.0
const BTN_FONT_SIZE: int = 22
const SEPARATION_PX: int = 6
const MARGIN_PX: float = 16.0

const COLOR_NORMAL: Color = Color(0.18, 0.20, 0.24, 0.92)
const COLOR_HOVER: Color = Color(0.30, 0.34, 0.40, 0.95)
const COLOR_ACTIVE_SPEED: Color = Color(0.20, 0.50, 0.85, 1.00)   # blue
const COLOR_ACTIVE_PAUSE: Color = Color(0.85, 0.30, 0.30, 1.00)   # red
const COLOR_TEXT: Color = Color(0.95, 0.95, 0.95, 1.0)


# ─── State ───────────────────────────────────────────────────────────────────

var _pause_btn: Button = null
var _speed_btns: Array[Button] = []  # parallel to TimeManager.ALLOWED_SPEEDS

# Pre-built StyleBoxFlat instances. We allocate them once and mutate the
# pointed-to button override each highlight refresh, instead of calling
# add_theme_stylebox_override every frame.
var _sb_normal: StyleBoxFlat = null
var _sb_active_speed: StyleBoxFlat = null
var _sb_active_pause: StyleBoxFlat = null


# ─── Lifecycle ───────────────────────────────────────────────────────────────

func _ready() -> void:
	_build_ui()
	_connect_event_bus()
	_refresh_highlight()


func _exit_tree() -> void:
	# Defensive disconnect — autoloads survive scene changes, panel doesn't.
	if EventBus.battle_paused.is_connected(_on_paused):
		EventBus.battle_paused.disconnect(_on_paused)
	if EventBus.battle_resumed.is_connected(_on_resumed):
		EventBus.battle_resumed.disconnect(_on_resumed)
	if EventBus.battle_speed_changed.is_connected(_on_speed_changed):
		EventBus.battle_speed_changed.disconnect(_on_speed_changed)


# ─── UI Build ────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	# Anchor the panel to top-right corner.
	anchor_left = 1.0
	anchor_top = 0.0
	anchor_right = 1.0
	anchor_bottom = 0.0
	# Total width:  5 buttons × BTN_W + 4 × separation
	var total_w: float = 5.0 * BTN_W + 4.0 * float(SEPARATION_PX)
	offset_left = -total_w - MARGIN_PX
	offset_top = MARGIN_PX
	offset_right = -MARGIN_PX
	offset_bottom = MARGIN_PX + BTN_H
	mouse_filter = Control.MOUSE_FILTER_PASS

	# Build the styleboxes once.
	_sb_normal = _make_stylebox(COLOR_NORMAL)
	_sb_active_speed = _make_stylebox(COLOR_ACTIVE_SPEED)
	_sb_active_pause = _make_stylebox(COLOR_ACTIVE_PAUSE)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", SEPARATION_PX)
	hbox.anchor_right = 1.0
	hbox.anchor_bottom = 1.0
	hbox.offset_right = 0.0
	hbox.offset_bottom = 0.0
	add_child(hbox)

	_pause_btn = _make_button("⏸", _on_pause_pressed)
	hbox.add_child(_pause_btn)

	_speed_btns.clear()
	var labels: Array[String] = ["½×", "1×", "2×", "4×"]
	for i in range(TimeManager.ALLOWED_SPEEDS.size()):
		var btn: Button = _make_button(labels[i], _on_speed_pressed.bind(i))
		_speed_btns.append(btn)
		hbox.add_child(btn)


func _make_button(label: String, cb: Callable) -> Button:
	var b: Button = Button.new()
	b.custom_minimum_size = Vector2(BTN_W, BTN_H)
	b.text = label
	b.add_theme_font_size_override("font_size", BTN_FONT_SIZE)
	b.add_theme_color_override("font_color", COLOR_TEXT)
	b.add_theme_color_override("font_hover_color", COLOR_TEXT)
	b.add_theme_color_override("font_pressed_color", COLOR_TEXT)
	b.add_theme_stylebox_override("normal", _sb_normal)
	b.add_theme_stylebox_override("hover", _make_stylebox(COLOR_HOVER))
	b.add_theme_stylebox_override("pressed", _sb_active_speed)
	b.add_theme_stylebox_override("focus", _make_stylebox(COLOR_NORMAL))
	b.focus_mode = Control.FOCUS_NONE  # don't trap keyboard 1/2/3/4 input
	b.pressed.connect(cb)
	return b


func _make_stylebox(color: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = color
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


# ─── EventBus wiring ─────────────────────────────────────────────────────────

func _connect_event_bus() -> void:
	EventBus.battle_paused.connect(_on_paused)
	EventBus.battle_resumed.connect(_on_resumed)
	EventBus.battle_speed_changed.connect(_on_speed_changed)


func _on_paused() -> void:
	_refresh_highlight()


func _on_resumed() -> void:
	_refresh_highlight()


func _on_speed_changed(_multiplier: float) -> void:
	_refresh_highlight()


# ─── Button handlers ─────────────────────────────────────────────────────────

func _on_pause_pressed() -> void:
	TimeManager.toggle_pause()


func _on_speed_pressed(idx: int) -> void:
	# Setting a speed while paused doesn't auto-resume by design (RTS muscle
	# memory). If the player hits a speed button while paused, they're
	# probably planning to resume next, so we *also* un-pause.
	# This is a UI-layer concession; the model-level set_speed_index keeps
	# pause-while-changing-speed semantics for tests / other entry points.
	TimeManager.set_speed_index(idx)
	if TimeManager.is_paused():
		TimeManager.resume()


# ─── Highlight rendering ─────────────────────────────────────────────────────

func _refresh_highlight() -> void:
	if _pause_btn == null:
		return  # _build_ui hasn't run yet (defensive for headless tests)
	var paused: bool = TimeManager.is_paused()
	var active_idx: int = TimeManager.get_speed_index()

	# Pause button: red when paused, normal otherwise.
	_set_btn_active(_pause_btn,
		paused, _sb_active_pause)

	# Speed buttons: blue on the active index, only when NOT paused.
	for i in range(_speed_btns.size()):
		var is_active: bool = (not paused) and (i == active_idx)
		_set_btn_active(_speed_btns[i], is_active, _sb_active_speed)


func _set_btn_active(btn: Button, active: bool, active_sb: StyleBoxFlat) -> void:
	btn.add_theme_stylebox_override(
		"normal", active_sb if active else _sb_normal)


# ─── Test helpers (used by GUT) ──────────────────────────────────────────────

## Returns the pause Button (for tests to simulate pressed.emit()).
func get_pause_button() -> Button:
	return _pause_btn


## Returns the speed Button at index (for test press injection).
## Index must be valid w.r.t. TimeManager.ALLOWED_SPEEDS.
func get_speed_button(idx: int) -> Button:
	if idx < 0 or idx >= _speed_btns.size():
		return null
	return _speed_btns[idx]


## True if the visual is currently highlighting the pause state.
func is_pause_highlighted() -> bool:
	if _pause_btn == null:
		return false
	return _pause_btn.get_theme_stylebox("normal") == _sb_active_pause


## Returns the index of the speed button currently highlighted as active,
## or -1 if none (e.g., paused state suppresses speed highlight).
func active_speed_highlight_index() -> int:
	for i in range(_speed_btns.size()):
		if _speed_btns[i].get_theme_stylebox("normal") == _sb_active_speed:
			return i
	return -1
