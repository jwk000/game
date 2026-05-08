class_name BaseCampCamera extends Camera2D

const MIN_ZOOM: float = 0.5
const MAX_ZOOM: float = 2.0
const PAN_MARGIN: int = 256

var _drag_start: Vector2
var _is_dragging: bool = false
var _touch_points: Dictionary = {}
var _start_pinch_distance: float = 0.0
var _start_zoom: Vector2 = Vector2.ONE

func _ready() -> void:
	center_on_grid()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_step(0.1, get_global_mouse_position())
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_step(-0.1, get_global_mouse_position())
		elif event.button_index == MOUSE_BUTTON_MIDDLE or event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_is_dragging = true
			else:
				_is_dragging = false
	elif event is InputEventMouseMotion:
		if _is_dragging:
			position -= event.relative / zoom.x
			_clamp_pan()
	
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touch_points[event.index] = event.position
			if _touch_points.size() == 2:
				_start_pinch_distance = _get_pinch_distance()
				_start_zoom = zoom
		else:
			_touch_points.erase(event.index)
	elif event is InputEventScreenDrag:
		_touch_points[event.index] = event.position
		if _touch_points.size() == 2:
			var current_distance = _get_pinch_distance()
			if _start_pinch_distance > 0:
				var factor = current_distance / _start_pinch_distance
				var target_z = clampf(_start_zoom.x * factor, MIN_ZOOM, MAX_ZOOM)
				var center = (_touch_points.values()[0] + _touch_points.values()[1]) / 2.0
				var world_center = get_canvas_transform().affine_inverse() * center
				_apply_zoom_immediate(target_z, world_center)
		elif _touch_points.size() == 1:
			position -= event.relative / zoom.x
			_clamp_pan()

func _get_pinch_distance() -> float:
	if _touch_points.size() < 2: return 0.0
	var pts = _touch_points.values()
	return pts[0].distance_to(pts[1])

func _zoom_step(amount: float, target_world_pos: Vector2) -> void:
	var target_z = clampf(zoom.x + amount, MIN_ZOOM, MAX_ZOOM)
	zoom_to(target_z, target_world_pos)

func _apply_zoom_immediate(z: float, center: Vector2 = Vector2.ZERO) -> void:
	z = clampf(z, MIN_ZOOM, MAX_ZOOM)
	if center != Vector2.ZERO:
		var offset = position - center
		position = center + offset * (zoom.x / z)
	zoom = Vector2(z, z)
	_clamp_pan()

func zoom_to(target_zoom: float, target_world_pos: Vector2) -> void:
	target_zoom = clampf(target_zoom, MIN_ZOOM, MAX_ZOOM)
	var tween = create_tween()
	var new_zoom = Vector2(target_zoom, target_zoom)
	var offset = position - target_world_pos
	var new_pos = target_world_pos + offset * (zoom.x / target_zoom)
	
	tween.set_parallel(true)
	tween.tween_property(self, "zoom", new_zoom, 0.2)
	tween.tween_property(self, "position", new_pos, 0.2)
	tween.chain().tween_callback(_clamp_pan)

func center_on_grid() -> void:
	position = Vector2(512, 512)
	zoom = Vector2.ONE
	_clamp_pan()

func _clamp_pan() -> void:
	var min_pan = -PAN_MARGIN
	var max_pan = 1024 + PAN_MARGIN
	position.x = clampf(position.x, min_pan, max_pan)
	position.y = clampf(position.y, min_pan, max_pan)
