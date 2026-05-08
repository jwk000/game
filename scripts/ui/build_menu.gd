class_name BuildMenu extends PopupPanel

signal building_selected(building_id: StringName)
signal closed()

var _building_list: VBoxContainer
var _footer: HBoxContainer
var _cost_label: Label
var _cancel_btn: Button
var _confirm_btn: Button
var _close_btn: Button

var _buildings: Array[BuildingData] = []
var _selected_building_id: StringName = &""

var _tooltip: PopupPanel
var _tooltip_label: Label
var _press_timer: Timer
var _pressed_building_id: StringName = &""
var _is_confirming: bool = false

func _ready() -> void:
	exclusive = true
	min_size = Vector2i(720, 960)
	
	_building_list = get_node("MarginContainer/VBoxContainer/ScrollContainer/BuildingList") as VBoxContainer
	_footer = get_node("MarginContainer/VBoxContainer/Footer") as HBoxContainer
	_cost_label = get_node("MarginContainer/VBoxContainer/Footer/CostLabel") as Label
	_cancel_btn = get_node("MarginContainer/VBoxContainer/Footer/CancelBtn") as Button
	_confirm_btn = get_node("MarginContainer/VBoxContainer/Footer/ConfirmBtn") as Button
	_close_btn = get_node("MarginContainer/VBoxContainer/Header/CloseBtn") as Button
	
	_close_btn.pressed.connect(_on_close_pressed)
	_cancel_btn.pressed.connect(_on_cancel_pressed)
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	popup_hide.connect(_on_popup_hide)
	
	_setup_tooltip()

func _setup_tooltip() -> void:
	_tooltip = PopupPanel.new()
	_tooltip.exclusive = false
	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 8)
	m.add_theme_constant_override("margin_right", 8)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	_tooltip_label = Label.new()
	m.add_child(_tooltip_label)
	_tooltip.add_child(m)
	add_child(_tooltip)
	
	_press_timer = Timer.new()
	_press_timer.one_shot = true
	_press_timer.wait_time = 0.6
	_press_timer.timeout.connect(_on_long_press_timeout)
	add_child(_press_timer)

func open() -> void:
	_is_confirming = false
	_load_buildings()
	_populate_list()
	_selected_building_id = &""
	if _footer:
		_footer.hide()
	
	for child in _building_list.get_children():
		if child is PanelContainer:
			var style: StyleBoxFlat = child.get_theme_stylebox("panel") as StyleBoxFlat
			if style:
				style.bg_color = Color(0.2, 0.2, 0.2, 1.0)
			
	popup_centered(Vector2i(720, 960))

func close() -> void:
	hide()

func _load_buildings() -> void:
	_buildings.clear()
	var dir: DirAccess = DirAccess.open("res://resources/buildings/human/")
	if dir:
		dir.list_dir_begin()
		var file_name: String = dir.get_next()
		while file_name != "":
			if not dir.current_is_dir() and (file_name.ends_with(".tres") or file_name.ends_with(".res")):
				var res: Resource = load("res://resources/buildings/human/" + file_name)
				if res is BuildingData:
					_buildings.append(res)
			file_name = dir.get_next()
	
	_buildings.sort_custom(_sort_buildings)

func _sort_buildings(a: BuildingData, b: BuildingData) -> bool:
	var a_is_hq: bool = (a.category == BuildingData.Category.HOLD)
	var b_is_hq: bool = (b.category == BuildingData.Category.HOLD)
	if a_is_hq and not b_is_hq:
		return true
	if b_is_hq and not a_is_hq:
		return false
		
	if a.unlock_at_hold_level != b.unlock_at_hold_level:
		return a.unlock_at_hold_level < b.unlock_at_hold_level
		
	return String(a.building_id) < String(b.building_id)

func _populate_list() -> void:
	# Remove and free immediately (not queue_free) so node names don't collide with new entries.
	for child in _building_list.get_children():
		_building_list.remove_child(child)
		child.queue_free()
	
	var hq_level: int = BuildingManager.get_hq_level()
	
	for bd in _buildings:
		var entry: Control = _make_entry(bd, hq_level)
		_building_list.add_child(entry)

enum EntryState {
	HQ,
	LOCKED,
	MAX_INSTANCES,
	CANT_AFFORD,
	AVAILABLE
}

func _get_entry_state(bd: BuildingData, hq_level: int) -> EntryState:
	if bd.category == BuildingData.Category.HOLD:
		return EntryState.HQ
		
	if hq_level < bd.unlock_at_hold_level:
		return EntryState.LOCKED
		
	if bd.max_instances > 0 and BuildingManager.count_instances(bd.building_id) >= bd.max_instances:
		return EntryState.MAX_INSTANCES
		
	var cost_gold: int = bd.get_cost_gold_at(1)
	var cost_wood: int = bd.get_cost_wood_at(1)
	
	if GameState.resources.get("gold", 0) < cost_gold or GameState.resources.get("wood", 0) < cost_wood:
		return EntryState.CANT_AFFORD
		
	return EntryState.AVAILABLE

func _make_entry(bd: BuildingData, hq_level: int) -> Control:
	var state: EntryState = _get_entry_state(bd, hq_level)
	
	var pc: PanelContainer = PanelContainer.new()
	pc.name = String(bd.building_id)
	pc.custom_minimum_size.y = 120
	pc.mouse_filter = Control.MOUSE_FILTER_STOP
	
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.2, 0.2, 0.2, 1.0)
	pc.add_theme_stylebox_override("panel", style)
	
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.name = "HBoxContainer"
	hbox.add_theme_constant_override("separation", 16)
	pc.add_child(hbox)
	
	var icon: ColorRect = ColorRect.new()
	icon.custom_minimum_size = Vector2(96, 96)
	icon.color = Color("#4A6B8A")
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(icon)
	
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.name = "VBoxContainer"
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(vbox)
	
	var name_label: Label = Label.new()
	name_label.text = bd.display_name if bd.display_name != "" else String(bd.building_id)
	name_label.add_theme_font_size_override("font_size", 24)
	name_label.add_theme_font_size_override("bold", 1) # Note: this doesn't actually make it bold in Godot 4 without a font resource, but keeping it.
	vbox.add_child(name_label)
	
	var desc_label: Label = Label.new()
	desc_label.text = bd.description
	desc_label.add_theme_font_size_override("font_size", 18)
	if state == EntryState.LOCKED:
		desc_label.modulate = Color(0.6, 0.6, 0.6, 1.0)
	vbox.add_child(desc_label)
	
	var cost_row: HBoxContainer = HBoxContainer.new()
	cost_row.name = "HBoxContainer"
	vbox.add_child(cost_row)
	
	var cost_gold: int = bd.get_cost_gold_at(1)
	var cost_wood: int = bd.get_cost_wood_at(1)
	var build_time: float = bd.get_build_time_at(1)
	
	var gold_label: Label = Label.new()
	gold_label.name = "GoldLabel"
	gold_label.text = "💰 %d" % cost_gold
	cost_row.add_child(gold_label)
	
	var wood_label: Label = Label.new()
	wood_label.name = "WoodLabel"
	wood_label.text = "🪵 %d" % cost_wood
	cost_row.add_child(wood_label)
	
	var time_label: Label = Label.new()
	time_label.name = "TimeLabel"
	time_label.text = "⏱ %ds" % int(build_time)
	cost_row.add_child(time_label)
	
	if state == EntryState.CANT_AFFORD:
		# Specifically modulate cost labels as red for CANT_AFFORD
		gold_label.modulate = Color(1.0, 0.2, 0.2, 1.0)
		wood_label.modulate = Color(1.0, 0.2, 0.2, 1.0)
	
	var status_label: Label = Label.new()
	status_label.name = "StatusBadge"
	status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(status_label)
	
	if state == EntryState.HQ:
		pc.modulate = Color(1.0, 1.0, 1.0, 0.6)
		status_label.text = "主基地"
	elif state == EntryState.LOCKED:
		pc.modulate = Color(1.0, 1.0, 1.0, 0.4)
		status_label.text = "HQ Lv%d 解锁" % bd.unlock_at_hold_level
	elif state == EntryState.MAX_INSTANCES:
		pc.modulate = Color(1.0, 1.0, 1.0, 0.6)
		status_label.text = "已建上限 (%d/%d)" % [BuildingManager.count_instances(bd.building_id), bd.max_instances]
	elif state == EntryState.CANT_AFFORD:
		pc.modulate = Color(1.0, 1.0, 1.0, 1.0)
		status_label.text = "资源不足"
	elif state == EntryState.AVAILABLE:
		pc.modulate = Color(1.0, 1.0, 1.0, 1.0)
		status_label.text = "可建造"
		
	pc.gui_input.connect(_on_entry_gui_input.bind(bd, state, pc))
	
	return pc

func _on_entry_gui_input(event: InputEvent, bd: BuildingData, state: EntryState, pc: PanelContainer) -> void:
	if state == EntryState.HQ or state == EntryState.LOCKED or state == EntryState.MAX_INSTANCES:
		return
		
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed_building_id = bd.building_id
			_press_timer.start()
		else:
			if not _press_timer.is_stopped():
				_press_timer.stop()
				_select_building(bd, state, pc)
			_pressed_building_id = &""
	elif event is InputEventScreenTouch:
		if event.pressed:
			_pressed_building_id = bd.building_id
			_press_timer.start()
		else:
			if not _press_timer.is_stopped():
				_press_timer.stop()
				_select_building(bd, state, pc)
			_pressed_building_id = &""

func _on_long_press_timeout() -> void:
	if _pressed_building_id == &"": return
	
	var bd: BuildingData = null
	for b in _buildings:
		if b.building_id == _pressed_building_id:
			bd = b
			break
			
	if bd:
		var text: String = bd.display_name + " 升级消耗:\n"
		for i in range(1, bd.max_level + 1):
			text += "Lv%d: 💰 %d  🪵 %d  ⏱ %ds\n" % [
				i, 
				bd.get_cost_gold_at(i), 
				bd.get_cost_wood_at(i), 
				int(bd.get_build_time_at(i))
			]
		_tooltip_label.text = text
		_tooltip.popup_centered(Vector2i(300, 200))

func _select_building(bd: BuildingData, state: EntryState, pc: PanelContainer) -> void:
	_selected_building_id = bd.building_id
	
	for child in _building_list.get_children():
		if child is PanelContainer:
			var style: StyleBoxFlat = child.get_theme_stylebox("panel") as StyleBoxFlat
			if style:
				style.bg_color = Color(0.2, 0.2, 0.2, 1.0)
			
	var selected_style: StyleBoxFlat = pc.get_theme_stylebox("panel") as StyleBoxFlat
	if selected_style:
		selected_style.bg_color = Color(0.3, 0.3, 0.4, 1.0)
		
	_footer.show()
	_cost_label.text = "需要：💰 %d  🪵 %d  ⏱ %ds" % [
		bd.get_cost_gold_at(1),
		bd.get_cost_wood_at(1),
		int(bd.get_build_time_at(1))
	]
	
	_confirm_btn.disabled = (state != EntryState.AVAILABLE)

func _on_close_pressed() -> void:
	hide()

func _on_cancel_pressed() -> void:
	hide()

func _on_confirm_pressed() -> void:
	if _selected_building_id != &"":
		_is_confirming = true
		emit_signal("building_selected", _selected_building_id)
		hide()

func _on_popup_hide() -> void:
	if not _is_confirming:
		emit_signal("closed")

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()
