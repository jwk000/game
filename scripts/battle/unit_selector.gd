extends Node
class_name UnitSelector
##
## UnitSelector — converts a world-space click into a UnitBase selection
## event on EventBus (v0.0.8 T120).
##
## Usage:
##   var selector := UnitSelector.new()
##   selector.battle_scene = self            # for live unit query
##   selector.camera = $Camera2D             # for screen→world transform
##   add_child(selector)
##   # Selector listens to InputEventMouseButton globally and emits
##   # EventBus.unit_selected / .unit_deselected accordingly.
##
## Selection rules:
##   - Click within select_radius_world_px of any alive UnitBase → that
##     unit is selected. If multiple are in range, the closest wins.
##   - Click on empty space → deselect (emit unit_deselected) if there
##     was a selection.
##   - Right-click is ignored (reserved for future move/attack command).
##   - Touchscreen taps work via InputEventScreenTouch (mapped to a
##     synthetic mouse-button by Godot, but we accept both for safety
##     on Android).
##
## Architecture: this is a **stateful adapter**, not the source of truth.
## Selection state is broadcast via EventBus; widgets like UnitInfoPanel
## subscribe to EventBus directly. Multiple panels can react to the same
## selection without coupling them to UnitSelector.
##
## CAVEAT: We use battle_scene.get_all_live_units() (already exposed for
## boids steering) so UnitSelector is decoupled from how units are
## actually stored. As long as BattleScene exposes that method, the
## selector works.

# ─── Configuration ───────────────────────────────────────────────────────────

## Hit-test tolerance in world pixels. UnitBase.collision_radius is 16
## for typical units, but humans want a generous tap target on phones.
## 48 px ≈ a fingertip on a Honor 80 at 1× zoom.
@export var select_radius_world_px: float = 48.0

## If true, ignore clicks while the input is consumed by a Control under
## the cursor (so tapping the SpeedPanel doesn't deselect). On Android
## the GUI layer naturally consumes touches, but we need this on desktop.
@export var respect_gui_input: bool = true


# ─── Wiring (set by BattleScene before add_child) ────────────────────────────

var battle_scene: Node = null  ## Must expose get_all_live_units() -> Array
var camera: Camera2D = null    ## Used to convert screen px → world px


# ─── State ───────────────────────────────────────────────────────────────────

var _current_selection: Node = null  ## UnitBase or null


# ─── Lifecycle ───────────────────────────────────────────────────────────────

func _ready() -> void:
	# Process input even when SceneTree.paused — we want clicking units
	# while paused to inspect them. Engine.time_scale=0 doesn't pause
	# input dispatch, but defensive in case future code flips paused.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _exit_tree() -> void:
	# Clear any lingering selection so panels don't hold a stale ref.
	if _current_selection != null:
		_current_selection = null
		EventBus.unit_deselected.emit()


# ─── Public API ──────────────────────────────────────────────────────────────

## Returns the currently-selected UnitBase, or null.
func get_selection() -> Node:
	if _current_selection != null and not is_instance_valid(_current_selection):
		_current_selection = null
	return _current_selection


## Programmatic selection (used by tests and could power "tab to next
## unit" hotkeys later). Emits unit_selected; if u is null, emits
## unit_deselected. No-op if already selected.
func select(u: Node) -> void:
	if u == _current_selection:
		return
	if u == null:
		_clear_selection()
		return
	if not is_instance_valid(u):
		return
	_current_selection = u
	EventBus.unit_selected.emit(u)


func deselect() -> void:
	_clear_selection()


## Find the nearest live UnitBase to a world-space coordinate.
## Returns null if no unit is within select_radius_world_px.
## Public so tests and (future) AI assist can reuse the lookup.
func find_unit_at_world(world_pos: Vector2) -> Node:
	if battle_scene == null:
		return null
	if not battle_scene.has_method("get_all_live_units"):
		return null
	var units: Array = battle_scene.get_all_live_units()
	var best: Node = null
	var best_dist_sq: float = select_radius_world_px * select_radius_world_px
	for u in units:
		if u == null or not is_instance_valid(u):
			continue
		var d_sq: float = (u.global_position - world_pos).length_squared()
		if d_sq <= best_dist_sq:
			best = u
			best_dist_sq = d_sq
	return best


# ─── Input handling ──────────────────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	# Only react to LEFT button press (or single-finger tap on Android,
	# which arrives as InputEventScreenTouch — we handle that branch too).
	# Why _unhandled_input not _input: we want the SpeedPanel's Buttons
	# (and any future GUI) to absorb the click first. Godot already calls
	# accept_event() inside Control._gui_input when a button is hit, so
	# unhandled_input cleanly excludes UI taps.
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not mb.pressed:
			return
		_handle_world_click(mb.position)
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		# Only on press (not release); index 0 = primary finger.
		if not st.pressed or st.index != 0:
			return
		_handle_world_click(st.position)


func _handle_world_click(screen_pos: Vector2) -> void:
	if camera == null:
		return
	# Convert screen px → world px. Accounts for camera position + zoom.
	var world_pos: Vector2 = _screen_to_world(screen_pos)
	var hit: Node = find_unit_at_world(world_pos)
	if hit != null:
		select(hit)
	else:
		_clear_selection()


# Convert viewport-space coordinates to world coordinates relative to the
# attached camera. Mirrors what get_canvas_transform().affine_inverse()
# does, but explicit so we can unit-test without a live viewport.
func _screen_to_world(screen_pos: Vector2) -> Vector2:
	if camera == null:
		return screen_pos
	var viewport: Viewport = camera.get_viewport()
	if viewport == null:
		return screen_pos
	var canvas_xform: Transform2D = viewport.get_canvas_transform()
	return canvas_xform.affine_inverse() * screen_pos


# ─── Internals ───────────────────────────────────────────────────────────────

func _clear_selection() -> void:
	if _current_selection == null:
		return
	_current_selection = null
	EventBus.unit_deselected.emit()
