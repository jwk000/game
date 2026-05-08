class_name BaseCamp extends Node2D

@onready var _grid: BaseCampGrid = $Grid
@onready var _camera: BaseCampCamera = $Camera
@onready var _build_menu = $UI/BuildMenu
@onready var _build_btn: Button = $UI/BottomBar/BuildBtn
@onready var _placement_ui: CanvasLayer = $PlacementUI

var _placement_mode: bool = false
var _placement_building_id: StringName = &""
var _placement_preview: Sprite2D

func _ready() -> void:
	if not GameState.buildings.has("hq"):
		GameState.buildings["hq"] = {
			"building_id": "hq_human",
			"level": 1,
			"stage": GameEnums.BuildingStage.NORMAL,
			"grid_row": 3,
			"grid_col": 3,
			"size_w": 2,
			"size_h": 2
		}
	else:
		var hq_data = GameState.buildings["hq"]
		if not hq_data.has("grid_row") or not hq_data.has("grid_col"):
			hq_data["grid_row"] = 3
			hq_data["grid_col"] = 3
			hq_data["size_w"] = 2
			hq_data["size_h"] = 2
			
	_grid.sync_from_game_state()
	
	_build_btn.pressed.connect(_on_build_btn_pressed)
	_build_menu.building_selected.connect(_on_build_menu_building_selected)
	_grid.slot_clicked.connect(_on_grid_slot_clicked)
	$PlacementUI/CancelBtn.pressed.connect(_exit_placement_mode)

func _process(delta: float) -> void:
	if _placement_mode and is_instance_valid(_placement_preview):
		var mouse_pos = get_global_mouse_position()
		var cell = _grid.world_to_cell(mouse_pos)
		if cell.x != -1 and cell.y != -1:
			var size_w = 1
			var size_h = 1
			if _placement_building_id == &"hq":
				size_w = 2
				size_h = 2
			
			var center_x = (cell.y + size_w / 2.0) * _grid.CELL_SIZE
			var center_y = (cell.x + size_h / 2.0) * _grid.CELL_SIZE
			_placement_preview.position = Vector2(center_x, center_y)

func _on_build_btn_pressed() -> void:
	if is_instance_valid(_build_menu) and _build_menu.has_method("open"):
		_build_menu.open()
	else:
		_build_menu.visible = true

func _on_build_menu_building_selected(building_id: StringName) -> void:
	_enter_placement_mode(building_id)

func _enter_placement_mode(building_id: StringName) -> void:
	_placement_mode = true
	_placement_building_id = building_id
	_placement_ui.visible = true
	
	if is_instance_valid(_placement_preview):
		_placement_preview.queue_free()
		
	_placement_preview = Sprite2D.new()
	var tex = load("res://art/buildings/human/%s.png" % building_id)
	if tex:
		_placement_preview.texture = tex
	_placement_preview.modulate.a = 0.5
	
	var size_w = 2 if building_id == &"hq" else 1
	var scale_factor = (_grid.CELL_SIZE * size_w) / 64.0
	_placement_preview.scale = Vector2(scale_factor, scale_factor)
	add_child(_placement_preview)

func _exit_placement_mode() -> void:
	_placement_mode = false
	_placement_building_id = &""
	_placement_ui.visible = false
	if is_instance_valid(_placement_preview):
		_placement_preview.queue_free()

func _on_grid_slot_clicked(row: int, col: int) -> void:
	if not _placement_mode:
		return
		
	var size_w = 2 if _placement_building_id == &"hq" else 1
	var size_h = 2 if _placement_building_id == &"hq" else 1
	
	if not _grid.can_place(row, col, size_w, size_h):
		_show_invalid_placement_feedback()
		return
		
	var slot_id: StringName = _grid.generate_slot_id(_placement_building_id, row, col)
	var res: Dictionary = BuildingManager.enqueue_construction(_placement_building_id, slot_id)
	
	# enqueue_construction returns {"ok": bool, "err": String, "job_id": StringName}.
	# success → ok=true; failure → ok=false (err is the code string).
	if not res.get("ok", false):
		# Failed (e.g., insufficient_funds, queue_full) — stay in placement mode for retry.
		_show_invalid_placement_feedback()
		return
	
	# Success: render placeholder sprite + persist grid coords + exit placement.
	_grid.place_building(slot_id, _placement_building_id, row, col, size_w, size_h)
	var s: Sprite2D = _grid._sprites.get(slot_id)
	if s:
		s.modulate.a = 0.7
	
	if not GameState.buildings.has(slot_id):
		GameState.buildings[slot_id] = {}
	GameState.buildings[slot_id]["grid_row"] = row
	GameState.buildings[slot_id]["grid_col"] = col
	GameState.buildings[slot_id]["size_w"] = size_w
	GameState.buildings[slot_id]["size_h"] = size_h
	
	_exit_placement_mode()

func _show_invalid_placement_feedback() -> void:
	if is_instance_valid(_placement_preview):
		var orig_modulate = _placement_preview.modulate
		_placement_preview.modulate = Color.RED
		await get_tree().create_timer(0.2).timeout
		if is_instance_valid(_placement_preview):
			_placement_preview.modulate = orig_modulate
