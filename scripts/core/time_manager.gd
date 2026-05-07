extends Node
##
## Time Manager (Autoload singleton).
##
## Owns battle pause + speed multiplier state and pushes it to
## Engine.time_scale + EventBus. Gameplay code MUST NOT directly modify
## Engine.time_scale; battle UI binds to its signals only.
##
## State model:
##   speed ∈ ALLOWED_SPEEDS (0.5 / 1 / 2 / 4)
##   paused ∈ {false, true}    (independent of speed; un-pause restores)
##   effective time_scale = paused ? 0.0 : speed
##
## v0.0.8 T120 expansion: added 0.5× slow-mo and 4× very-fast tiers, plus
## an index-based set_speed_index() entry point so keyboard shortcuts and
## the (future) on-screen SpeedPanel buttons share one path.
##
## CAVEAT: Engine.time_scale also slows audio playback and any non-pause-
## exempt tween. For an MVP that's the cheapest model and matches what
## RTS players expect ("press 4, the whole world goes brrr"). If a UI
## tween needs to ignore pause, set its parent node to PROCESS_MODE_ALWAYS.
##
## CAVEAT: When the battle scene tears down we don't reset Engine.time_scale
## here (autoload outlives scenes); the BattleScene._exit_tree calls
## TimeManager.reset() instead. Tests must do the same to avoid leaking
## time_scale across test cases.

## All allowed multipliers in ascending order. UI buttons line up by index.
const ALLOWED_SPEEDS: Array[float] = [0.5, 1.0, 2.0, 4.0]

## Default tier (index 1 = 1.0×). Used by reset() and on initial _ready.
const DEFAULT_SPEED_INDEX: int = 1

# ─── State ───────────────────────────────────────────────────────────────────

var _speed_index: int = DEFAULT_SPEED_INDEX
var _is_paused: bool = false


# ─── Lifecycle ───────────────────────────────────────────────────────────────

func _ready() -> void:
	# Run input + process even when SceneTree.paused is true (we use
	# Engine.time_scale=0 instead of SceneTree.paused, but defensive in
	# case future code flips paused as well — TimeManager must always
	# react to user un-pause input).
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Make sure we boot at 1× regardless of editor / previous-session leak.
	_apply_to_engine()


func _input(event: InputEvent) -> void:
	# ui_pause is bound to ESC + SPACE in project.godot. ESC is also
	# ui_cancel which BattleScene catches first to leave to menu — that
	# means in practice only SPACE reaches here, which is exactly what
	# we want (ESC = quit battle, SPACE = pause).
	#
	# UPDATE: BattleScene uses is_action_pressed("ui_cancel") and the
	# input is propagated, so we explicitly ignore ESC here to avoid
	# firing pause on the same press that quits the battle.
	if event.is_action_pressed("ui_pause"):
		if event is InputEventKey and (event as InputEventKey).keycode == KEY_ESCAPE:
			return  # let BattleScene handle ESC → quit
		toggle_pause()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_speed_slow"):
		set_speed_index(0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_speed_normal"):
		set_speed_index(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_speed_fast"):
		set_speed_index(2)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_speed_very_fast"):
		set_speed_index(3)
		get_viewport().set_input_as_handled()


# ─── Public API ──────────────────────────────────────────────────────────────

func get_speed() -> float:
	return ALLOWED_SPEEDS[_speed_index]


func get_speed_index() -> int:
	return _speed_index


func is_paused() -> bool:
	return _is_paused


## Effective time scale (0 when paused, else current speed).
func effective_scale() -> float:
	return 0.0 if _is_paused else get_speed()


## Set speed by absolute multiplier. Snaps to the nearest allowed value.
## Idempotent; emits EventBus.battle_speed_changed only on actual change.
func set_speed(multiplier: float) -> void:
	var idx: int = _snap_to_index(multiplier)
	set_speed_index(idx)


## Set speed by index into ALLOWED_SPEEDS (0..3). Out-of-range is ignored.
## This is the path keyboard 1/2/3/4 shortcuts and SpeedPanel buttons
## both go through. Does NOT toggle pause; setting a speed while paused
## changes what speed will resume to (matching RTS muscle memory: press
## "4" mid-pause to set up a fast resume).
func set_speed_index(idx: int) -> void:
	if idx < 0 or idx >= ALLOWED_SPEEDS.size():
		return
	if idx == _speed_index:
		return
	_speed_index = idx
	if not _is_paused:
		_apply_to_engine()
	EventBus.battle_speed_changed.emit(get_speed())


## Set pause flag. Idempotent. Emits paused/resumed only on transition.
func set_paused(p: bool) -> void:
	if p == _is_paused:
		return
	_is_paused = p
	_apply_to_engine()
	if _is_paused:
		EventBus.battle_paused.emit()
	else:
		EventBus.battle_resumed.emit()


func pause() -> void:
	set_paused(true)


func resume() -> void:
	set_paused(false)


func toggle_pause() -> void:
	set_paused(not _is_paused)


## Reset to (1×, un-paused). Called by BattleScene._exit_tree() and
## by tests' teardown to avoid Engine.time_scale leaking between cases.
func reset() -> void:
	var emitted_resume: bool = false
	if _is_paused:
		_is_paused = false
		emitted_resume = true
	var changed_speed: bool = (_speed_index != DEFAULT_SPEED_INDEX)
	_speed_index = DEFAULT_SPEED_INDEX
	_apply_to_engine()
	if emitted_resume:
		EventBus.battle_resumed.emit()
	if changed_speed:
		EventBus.battle_speed_changed.emit(get_speed())


# ─── Internals ───────────────────────────────────────────────────────────────

func _apply_to_engine() -> void:
	Engine.time_scale = effective_scale()


func _snap_to_index(multiplier: float) -> int:
	# Snap to closest allowed index. Used by absolute set_speed() so a
	# stray 1.7× input from a slider lands on 2× rather than rejected.
	var best: int = 0
	var best_diff: float = absf(multiplier - ALLOWED_SPEEDS[0])
	for i in range(1, ALLOWED_SPEEDS.size()):
		var d: float = absf(multiplier - ALLOWED_SPEEDS[i])
		if d < best_diff:
			best = i
			best_diff = d
	return best
