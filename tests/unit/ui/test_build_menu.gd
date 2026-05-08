extends GutTest

var _saved_resources: Dictionary
var _saved_buildings: Dictionary

func before_each() -> void:
	_saved_resources = GameState.resources.duplicate(true)
	_saved_buildings = GameState.buildings.duplicate(true)

	GameState.resources = {
		"gold": 9999,
		"wood": 9999,
		"food": 9999,
		"mana_crystal": 9999,
		"special": 0,
	}
	GameState.buildings = {
		"hq": {"building_id": "hq_human", "level": 1, "stage": 0}
	}

func after_each() -> void:
	if GameState.has_method("reset_for_new_game"):
		GameState.reset_for_new_game()
	else:
		GameState.resources = _saved_resources
		GameState.buildings = _saved_buildings

func _create_menu() -> BuildMenu:
	var menu: BuildMenu = preload("res://scenes/ui/build_menu.tscn").instantiate()
	add_child_autofree(menu)
	return menu

func test_open_populates_9_entries() -> void:
	var menu: BuildMenu = _create_menu()
	menu.open()
	var list: VBoxContainer = menu._building_list
	assert_eq(list.get_child_count(), 9, "Should have 9 building entries")

func test_entries_sorted_hq_first_then_unlock_level() -> void:
	var menu: BuildMenu = _create_menu()
	menu.open()
	var list: VBoxContainer = menu._building_list
	var children = list.get_children()
	assert_eq(children[0].name, "hq_human", "HQ should be first")
	
	var last_unlock: int = 1
	for i in range(1, children.size()):
		var bd: BuildingData = menu._buildings[i]
		assert_gte(bd.unlock_at_hold_level, last_unlock, "Should be sorted by unlock level")
		last_unlock = bd.unlock_at_hold_level

func test_locked_entry_when_hq_too_low() -> void:
	var menu: BuildMenu = _create_menu()
	menu.open()
	var list: VBoxContainer = menu._building_list
	
	var locked_entry: Control = null
	var target_bd: BuildingData = null
	
	for i in range(list.get_child_count()):
		var bd: BuildingData = menu._buildings[i]
		if bd.unlock_at_hold_level >= 3:
			locked_entry = list.get_child(i)
			target_bd = bd
			break
			
	assert_not_null(locked_entry, "Should find an entry requiring HQ >= 3")
	
	var badge: Label = locked_entry.get_node("HBoxContainer/StatusBadge") as Label
	var expected_text = "HQ Lv%d 解锁" % target_bd.unlock_at_hold_level
	assert_true(badge.text.find(expected_text) != -1, "Badge should show unlock requirement: " + badge.text)
	
	var event1: InputEventMouseButton = InputEventMouseButton.new()
	event1.button_index = MOUSE_BUTTON_LEFT
	event1.pressed = true
	menu._on_entry_gui_input(event1, target_bd, menu.EntryState.LOCKED, locked_entry as PanelContainer)
	
	var event2: InputEventMouseButton = InputEventMouseButton.new()
	event2.button_index = MOUSE_BUTTON_LEFT
	event2.pressed = false
	menu._on_entry_gui_input(event2, target_bd, menu.EntryState.LOCKED, locked_entry as PanelContainer)
	
	# Default button state should also be disabled or stay disabled
	assert_true(menu._confirm_btn.disabled or not menu._footer.visible, "Confirm should stay disabled or hidden")

func test_unlocked_entry_when_hq_high() -> void:
	GameState.buildings["hq"]["level"] = 5
	var menu: BuildMenu = _create_menu()
	menu.open()
	var list: VBoxContainer = menu._building_list
	
	for i in range(1, list.get_child_count()):
		var bd: BuildingData = menu._buildings[i]
		if bd.unlock_at_hold_level <= 5:
			var entry: Control = list.get_child(i)
			var badge: Label = entry.get_node("HBoxContainer/StatusBadge") as Label
			assert_true(badge.text.find("解锁") == -1, "Should not be locked")

func test_max_instances_grayed() -> void:
	var bd: BuildingData = load("res://resources/buildings/human/farm_human.tres")
	assert_gt(bd.max_instances, 0, "Farm must have a max_instances > 0 for this test")
	
	# Seed max instances
	for i in range(bd.max_instances):
		GameState.buildings["farm_slot_%d" % i] = {"building_id": "farm_human", "level": 1, "stage": 0}
		
	var menu: BuildMenu = _create_menu()
	menu.open()
	var list: VBoxContainer = menu._building_list
	
	var farm_entry: Control = list.get_node("farm_human")
	assert_not_null(farm_entry, "Farm entry should exist")
	
	var badge: Label = farm_entry.get_node("HBoxContainer/StatusBadge") as Label
	assert_true(badge.text.find("已建上限") != -1, "Badge should show max instances")
	assert_eq(farm_entry.modulate, Color(1.0, 1.0, 1.0, 0.6), "Should be partially transparent")

func test_cant_afford_status_red() -> void:
	GameState.resources["gold"] = 0
	var menu: BuildMenu = _create_menu()
	menu.open()
	
	var list: VBoxContainer = menu._building_list
	var farm_entry: Control = list.get_node("farm_human")
	var badge: Label = farm_entry.get_node("HBoxContainer/StatusBadge") as Label
	
	assert_true(badge.text.find("资源不足") != -1, "Badge should show can't afford")
	
	var bd: BuildingData = load("res://resources/buildings/human/farm_human.tres")
	var event1: InputEventMouseButton = InputEventMouseButton.new()
	event1.button_index = MOUSE_BUTTON_LEFT
	event1.pressed = true
	menu._on_entry_gui_input(event1, bd, menu.EntryState.CANT_AFFORD, farm_entry as PanelContainer)
	
	var event2: InputEventMouseButton = InputEventMouseButton.new()
	event2.button_index = MOUSE_BUTTON_LEFT
	event2.pressed = false
	menu._on_entry_gui_input(event2, bd, menu.EntryState.CANT_AFFORD, farm_entry as PanelContainer)
	
	assert_true(menu._confirm_btn.disabled, "Confirm should be disabled")
	var gold_label: Label = farm_entry.get_node("HBoxContainer/VBoxContainer/HBoxContainer/GoldLabel") as Label
	assert_gt(gold_label.modulate.r, gold_label.modulate.g, "Cost label should be tinted red")

func test_available_entry_emits_signal_on_confirm() -> void:
	var menu: BuildMenu = _create_menu()
	watch_signals(menu)
	menu.open()
	
	var list: VBoxContainer = menu._building_list
	var farm_entry: Control = list.get_node("farm_human")
	var bd: BuildingData = load("res://resources/buildings/human/farm_human.tres")
	
	var event1: InputEventMouseButton = InputEventMouseButton.new()
	event1.button_index = MOUSE_BUTTON_LEFT
	event1.pressed = true
	menu._on_entry_gui_input(event1, bd, menu.EntryState.AVAILABLE, farm_entry as PanelContainer)
	
	var event2: InputEventMouseButton = InputEventMouseButton.new()
	event2.button_index = MOUSE_BUTTON_LEFT
	event2.pressed = false
	menu._on_entry_gui_input(event2, bd, menu.EntryState.AVAILABLE, farm_entry as PanelContainer)
	
	assert_false(menu._confirm_btn.disabled, "Confirm should be enabled")
	
	menu._confirm_btn.pressed.emit()
	assert_signal_emitted_with_parameters(menu, "building_selected", [&"farm_human"])
	assert_false(menu.visible, "Menu should close")

func test_cancel_emits_closed_no_selection() -> void:
	var menu: BuildMenu = _create_menu()
	watch_signals(menu)
	menu.open()
	
	menu._cancel_btn.pressed.emit()
	assert_signal_emitted(menu, "closed")
	assert_signal_not_emitted(menu, "building_selected", "Cancel must not emit building_selected")
	assert_false(menu.visible, "Menu should close")

func test_x_button_closes() -> void:
	var menu: BuildMenu = _create_menu()
	watch_signals(menu)
	menu.open()
	
	menu._close_btn.pressed.emit()
	assert_signal_emitted(menu, "closed")
	assert_false(menu.visible, "Menu should close")

func test_hq_row_always_disabled() -> void:
	var menu: BuildMenu = _create_menu()
	menu.open()
	var list: VBoxContainer = menu._building_list
	var hq_entry: Control = list.get_node("hq_human")
	var bd: BuildingData = load("res://resources/buildings/human/hq_human.tres")
	
	var event1: InputEventMouseButton = InputEventMouseButton.new()
	event1.button_index = MOUSE_BUTTON_LEFT
	event1.pressed = true
	menu._on_entry_gui_input(event1, bd, menu.EntryState.HQ, hq_entry as PanelContainer)
	
	var event2: InputEventMouseButton = InputEventMouseButton.new()
	event2.button_index = MOUSE_BUTTON_LEFT
	event2.pressed = false
	menu._on_entry_gui_input(event2, bd, menu.EntryState.HQ, hq_entry as PanelContainer)
	
	assert_true(menu._confirm_btn.disabled or not menu._footer.visible, "Confirm should be disabled for HQ")

func test_open_refreshes_state_each_time() -> void:
	var menu: BuildMenu = _create_menu()
	menu.open()
	
	var target_bd: BuildingData = null
	for i in range(menu._buildings.size()):
		if menu._buildings[i].unlock_at_hold_level == 3:
			target_bd = menu._buildings[i]
			break
	assert_not_null(target_bd, "Need at least one building requiring HQ Lv3")
			
	var entry1: Control = menu._building_list.get_node(String(target_bd.building_id))
	var badge1: Label = entry1.get_node("HBoxContainer/StatusBadge") as Label
	assert_true(badge1.text.find("解锁") != -1, "Should be locked initially")
	
	menu.close()
	GameState.buildings["hq"]["level"] = 5
	menu.open()
	# Wait one frame for queue_free()-ed children to be removed before lookup.
	await get_tree().process_frame
	await get_tree().process_frame
	
	var entry2: Control = menu._building_list.get_node(String(target_bd.building_id))
	var badge2: Label = entry2.get_node("HBoxContainer/StatusBadge") as Label
	assert_true(badge2.text.find("解锁") == -1, "Should be unlocked after HQ upgraded; got: " + badge2.text)

func test_cost_preview_shows_lv1_costs() -> void:
	var menu: BuildMenu = _create_menu()
	menu.open()
	
	var list: VBoxContainer = menu._building_list
	var farm_entry: Control = list.get_node("farm_human")
	var bd: BuildingData = load("res://resources/buildings/human/farm_human.tres")
	
	# Press → release pair (release within long-press window triggers tap → _select_building)
	var press_event: InputEventMouseButton = InputEventMouseButton.new()
	press_event.button_index = MOUSE_BUTTON_LEFT
	press_event.pressed = true
	menu._on_entry_gui_input(press_event, bd, menu.EntryState.AVAILABLE, farm_entry as PanelContainer)
	
	var release_event: InputEventMouseButton = InputEventMouseButton.new()
	release_event.button_index = MOUSE_BUTTON_LEFT
	release_event.pressed = false
	menu._on_entry_gui_input(release_event, bd, menu.EntryState.AVAILABLE, farm_entry as PanelContainer)
	
	var cost_str: String = menu._cost_label.text
	var gold_val: int = bd.get_cost_gold_at(1)
	var wood_val: int = bd.get_cost_wood_at(1)
	assert_true(cost_str.find(str(gold_val)) != -1, "Cost preview should contain gold cost (got: %s)" % cost_str)
	assert_true(cost_str.find(str(wood_val)) != -1, "Cost preview should contain wood cost (got: %s)" % cost_str)
