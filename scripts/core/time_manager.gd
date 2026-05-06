extends Node
##
## Time Manager (Autoload singleton).
##
## Controls battle pause / slow-mo / fast-forward via Engine.time_scale.
## Battle UI binds to its signals; gameplay code should not directly modify
## Engine.time_scale.
##
## Speed multipliers: 0 (paused) / 1 (normal) / 2 (fast).

const SPEED_PAUSED: float = 0.0
const SPEED_NORMAL: float = 1.0
const SPEED_FAST: float = 2.0

var _current_speed: float = SPEED_NORMAL
var _is_paused: bool = false
var _last_speed_before_pause: float = SPEED_NORMAL


func _ready() -> void:
	# Catch ESC / spacebar pause input globally
	process_mode = Node.PROCESS_MODE_ALWAYS


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_pause"):
		toggle_pause()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_speed_normal"):
		set_speed(SPEED_NORMAL)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_speed_fast"):
		set_speed(SPEED_FAST)
		get_viewport().set_input_as_handled()


func set_speed(multiplier: float) -> void:
	if multiplier == _current_speed:
		return
	_current_speed = multiplier
	Engine.time_scale = multiplier
	_is_paused = (multiplier == 0.0)
	EventBus.battle_speed_changed.emit(multiplier)
	print("[TimeManager] Speed -> %.2f" % multiplier)


func get_speed() -> float:
	return _current_speed


func is_paused() -> bool:
	return _is_paused


func pause() -> void:
	if _is_paused:
		return
	_last_speed_before_pause = _current_speed
	set_speed(SPEED_PAUSED)
	EventBus.battle_paused.emit()


func resume() -> void:
	if not _is_paused:
		return
	set_speed(_last_speed_before_pause if _last_speed_before_pause > 0.0 else SPEED_NORMAL)
	EventBus.battle_resumed.emit()


func toggle_pause() -> void:
	if _is_paused:
		resume()
	else:
		pause()


func reset() -> void:
	set_speed(SPEED_NORMAL)
