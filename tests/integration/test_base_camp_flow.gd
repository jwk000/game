extends GutTest

func before_each():
	GameState.reset_for_new_game()
	BuildingManager.reset_for_new_game()

func test_hq_auto_placed_at_center_on_load():
	var scene = preload("res://scenes/base/base_camp.tscn").instantiate()
	add_child_autofree(scene)
	
	var grid = scene._grid
	assert_false(grid.is_cell_free(3, 3), "HQ should occupy (3,3)")
	assert_false(grid.is_cell_free(4, 4), "HQ should occupy (4,4)")
	assert_eq(grid.get_slot_at(3, 3), &"hq")

func test_build_btn_opens_menu():
	var scene = preload("res://scenes/base/base_camp.tscn").instantiate()
	add_child_autofree(scene)
	
	scene._build_btn.pressed.emit()
	assert_true(scene._build_menu.visible)

func test_picking_building_enters_placement_mode():
	var scene = preload("res://scenes/base/base_camp.tscn").instantiate()
	add_child_autofree(scene)
	
	scene._build_menu.building_selected.emit(&"farm_human")
	assert_true(scene._placement_mode)
	assert_true(scene._placement_ui.visible)
	assert_eq(scene._placement_building_id, &"farm_human")
	assert_not_null(scene._placement_preview)

func test_clicking_empty_cell_enqueues_construction():
	GameState.resources["gold"] = 9999
	GameState.resources["wood"] = 9999
	
	var scene = preload("res://scenes/base/base_camp.tscn").instantiate()
	add_child_autofree(scene)
	
	scene._build_menu.building_selected.emit(&"farm_human")
	scene._grid.slot_clicked.emit(1, 1)
	
	var jobs = BuildingManager.get_all_jobs()
	assert_eq(jobs.size(), 1)
	assert_eq(BuildingManager._slot_for_job(jobs[0]), &"farm_human_r1_c1")
	assert_false(scene._placement_mode)

func test_clicking_occupied_cell_shows_invalid_feedback():
	var scene = preload("res://scenes/base/base_camp.tscn").instantiate()
	add_child_autofree(scene)
	
	scene._build_menu.building_selected.emit(&"farm_human")
	scene._grid.slot_clicked.emit(3, 3) # HQ cell
	
	var jobs = BuildingManager.get_all_jobs()
	assert_eq(jobs.size(), 0)
	assert_true(scene._placement_mode) # Still in placement mode

func test_cancel_exits_placement_mode():
	var scene = preload("res://scenes/base/base_camp.tscn").instantiate()
	add_child_autofree(scene)
	
	scene._build_menu.building_selected.emit(&"farm_human")
	scene._placement_ui.get_node("CancelBtn").pressed.emit()
	
	assert_false(scene._placement_mode)
	assert_false(scene._placement_ui.visible)

func test_insufficient_funds_stays_in_placement_mode():
	GameState.resources["gold"] = 0
	
	var scene = preload("res://scenes/base/base_camp.tscn").instantiate()
	add_child_autofree(scene)
	
	scene._build_menu.building_selected.emit(&"farm_human")
	scene._grid.slot_clicked.emit(1, 1)
	
	var jobs = BuildingManager.get_all_jobs()
	assert_eq(jobs.size(), 0)
	assert_true(scene._placement_mode)
