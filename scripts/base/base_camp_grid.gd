class_name BaseCampGrid extends Node2D

const CELL_SIZE: int = 128
const GRID_ROWS: int = 8
const GRID_COLS: int = 8

var _occupancy: Dictionary = {}
var _slot_to_anchor: Dictionary = {}
var _sprites: Dictionary = {}

var _touch_start_pos: Vector2
var _is_dragging: bool = false
const DRAG_THRESHOLD: float = 8.0

signal slot_clicked(row: int, col: int)
signal building_clicked(slot_id: StringName)

func _ready() -> void:
	var buildings_node = Node2D.new()
	buildings_node.name = "Buildings"
	add_child(buildings_node)
	
	var grid_lines = Node2D.new()
	grid_lines.name = "GridLines"
	grid_lines.draw.connect(_on_grid_lines_draw.bind(grid_lines))
	add_child(grid_lines)
	grid_lines.queue_redraw()

func _on_grid_lines_draw(lines_node: Node2D) -> void:
	var c = Color(0.33, 0.33, 0.33, 0.5)
	for r in range(GRID_ROWS + 1):
		lines_node.draw_line(Vector2(0, r * CELL_SIZE), Vector2(GRID_COLS * CELL_SIZE, r * CELL_SIZE), c, 2.0)
	for col in range(GRID_COLS + 1):
		lines_node.draw_line(Vector2(col * CELL_SIZE, 0), Vector2(col * CELL_SIZE, GRID_ROWS * CELL_SIZE), c, 2.0)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_touch_start_pos = event.position
				_is_dragging = false
			else:
				if not _is_dragging and event.position.distance_to(_touch_start_pos) < DRAG_THRESHOLD:
					_handle_click(get_global_mouse_position())
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touch_start_pos = event.position
			_is_dragging = false
		else:
			if not _is_dragging and event.position.distance_to(_touch_start_pos) < DRAG_THRESHOLD:
				_handle_click(get_canvas_transform().affine_inverse() * event.position)
	elif event is InputEventScreenDrag or (event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
		if event.position.distance_to(_touch_start_pos) >= DRAG_THRESHOLD:
			_is_dragging = true

func _handle_click(world_pos: Vector2) -> void:
	var cell = world_to_cell(world_pos)
	if cell.x != -1 and cell.y != -1:
		var slot_id = get_slot_at(cell.x, cell.y)
		if slot_id != &"":
			building_clicked.emit(slot_id)
		slot_clicked.emit(cell.x, cell.y)

func cell_world_pos(row: int, col: int) -> Vector2:
	return Vector2(col * CELL_SIZE + CELL_SIZE / 2.0, row * CELL_SIZE + CELL_SIZE / 2.0)

func world_to_cell(world_pos: Vector2) -> Vector2i:
	var col = int(floor(world_pos.x / CELL_SIZE))
	var row = int(floor(world_pos.y / CELL_SIZE))
	if not is_cell_in_grid(row, col):
		return Vector2i(-1, -1)
	return Vector2i(row, col)

func is_cell_in_grid(row: int, col: int) -> bool:
	return row >= 0 and row < GRID_ROWS and col >= 0 and col < GRID_COLS

func is_cell_free(row: int, col: int) -> bool:
	if not is_cell_in_grid(row, col):
		return false
	var key = Vector2i(row, col)
	return not _occupancy.has(key)

func can_place(anchor_row: int, anchor_col: int, size_w: int, size_h: int) -> bool:
	for r in range(anchor_row, anchor_row + size_h):
		for c in range(anchor_col, anchor_col + size_w):
			if not is_cell_free(r, c):
				return false
	return true

func place_building(slot_id: StringName, building_id: StringName, anchor_row: int, anchor_col: int, size_w: int, size_h: int) -> bool:
	if not can_place(anchor_row, anchor_col, size_w, size_h):
		return false
	
	var occ_info = {
		"slot_id": slot_id,
		"building_id": building_id,
		"anchor": Vector2i(anchor_row, anchor_col),
		"size_w": size_w,
		"size_h": size_h
	}
	
	for r in range(anchor_row, anchor_row + size_h):
		for c in range(anchor_col, anchor_col + size_w):
			_occupancy[Vector2i(r, c)] = occ_info
			
	_slot_to_anchor[slot_id] = Vector2i(anchor_row, anchor_col)
	
	# Spawn sprite
	var sprite = Sprite2D.new()
	var tex = load("res://art/buildings/human/%s.png" % building_id)
	if tex:
		sprite.texture = tex
	else:
		# Fallback or placeholder
		pass
		
	# Calculate center
	var center_x = (anchor_col + size_w / 2.0) * CELL_SIZE
	var center_y = (anchor_row + size_h / 2.0) * CELL_SIZE
	sprite.position = Vector2(center_x, center_y)
	
	# Assume sprite is 64x64, cell is 128x128.
	# Scale 1x1 building by 2.0
	var scale_factor = (CELL_SIZE * size_w) / 64.0
	sprite.scale = Vector2(scale_factor, scale_factor)
	
	var buildings_node = get_node_or_null("Buildings")
	if buildings_node:
		buildings_node.add_child(sprite)
	else:
		add_child(sprite)
		
	_sprites[slot_id] = sprite
	return true

func remove_building(slot_id: StringName) -> void:
	if not _slot_to_anchor.has(slot_id):
		return
	
	var anchor = _slot_to_anchor[slot_id]
	var info = _occupancy.get(anchor, null)
	if info:
		var size_w = info.get("size_w", 1)
		var size_h = info.get("size_h", 1)
		for r in range(anchor.x, anchor.x + size_h):
			for c in range(anchor.y, anchor.y + size_w):
				_occupancy.erase(Vector2i(r, c))
				
	_slot_to_anchor.erase(slot_id)
	
	if _sprites.has(slot_id):
		var sprite = _sprites[slot_id]
		if is_instance_valid(sprite):
			sprite.queue_free()
		_sprites.erase(slot_id)

func get_slot_at(row: int, col: int) -> StringName:
	var key = Vector2i(row, col)
	if _occupancy.has(key):
		return _occupancy[key].get("slot_id", &"")
	return &""

func get_anchor_for_slot(slot_id: StringName) -> Vector2i:
	return _slot_to_anchor.get(slot_id, Vector2i(-1, -1))

func generate_slot_id(building_id: StringName, anchor_row: int, anchor_col: int) -> StringName:
	if building_id == &"hq":
		return &"hq"
	return StringName("%s_r%d_c%d" % [building_id, anchor_row, anchor_col])

func clear_grid() -> void:
	_occupancy.clear()
	_slot_to_anchor.clear()
	for slot_id in _sprites.keys():
		var s = _sprites[slot_id]
		if is_instance_valid(s):
			s.queue_free()
	_sprites.clear()

func to_dict() -> Dictionary:
	var res = {}
	var processed_slots = {}
	for key in _occupancy.keys():
		var info = _occupancy[key]
		var slot_id = info["slot_id"]
		if not processed_slots.has(slot_id):
			res[slot_id] = {
				"building_id": info["building_id"],
				"anchor_row": info["anchor"].x,
				"anchor_col": info["anchor"].y,
				"size_w": info["size_w"],
				"size_h": info["size_h"]
			}
			processed_slots[slot_id] = true
	return res

func from_dict(data: Dictionary) -> void:
	clear_grid()
	for slot_id in data.keys():
		var d = data[slot_id]
		place_building(StringName(slot_id), StringName(d["building_id"]), d["anchor_row"], d["anchor_col"], d["size_w"], d["size_h"])

func sync_from_game_state() -> void:
	clear_grid()
	if GameState.buildings.is_empty():
		return
	for slot_id in GameState.buildings.keys():
		var b = GameState.buildings[slot_id]
		var building_id = b.get("building_id", &"")
		if building_id == &"":
			continue
			
		var r = b.get("grid_row", -1)
		var c = b.get("grid_col", -1)
		
		if r == -1 or c == -1:
			push_warning("Building %s (%s) lacks grid_row/grid_col, skipping." % [slot_id, building_id])
			continue
			
		var sw = b.get("size_w", 2 if building_id == &"hq" else 1)
		var sh = b.get("size_h", 2 if building_id == &"hq" else 1)
		
		var placed = place_building(StringName(slot_id), StringName(building_id), r, c, sw, sh)
		if placed:
			var job = BuildingManager.get_job_in_slot(-1) # Placeholder, we need to check if constructing? 
			# The requirements say "sync_from_game_state() -> void # rebuild from GameState.buildings"
			# Actually we might just need to set alpha if stage is constructing.
			# But for sync, just place it.
			var sprite = _sprites.get(StringName(slot_id))
			if sprite and b.get("stage", 0) == GameEnums.BuildingStage.UNDER_CONSTRUCTION:
				sprite.modulate.a = 0.7
