extends GutTest

func test_cell_world_pos_centered():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	var pos0 = grid.cell_world_pos(0, 0)
	assert_eq(pos0, Vector2(64, 64))
	
	var pos7 = grid.cell_world_pos(7, 7)
	assert_eq(pos7, Vector2(960, 960))

func test_world_to_cell_inverse():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	var pos = grid.cell_world_pos(3, 5)
	var cell = grid.world_to_cell(pos)
	assert_eq(cell, Vector2i(3, 5))

func test_world_to_cell_outside_grid():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	assert_eq(grid.world_to_cell(Vector2(-100, 50)), Vector2i(-1, -1))
	assert_eq(grid.world_to_cell(Vector2(2000, 2000)), Vector2i(-1, -1))

func test_is_cell_in_grid_bounds():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	assert_true(grid.is_cell_in_grid(0, 0))
	assert_true(grid.is_cell_in_grid(7, 7))
	assert_false(grid.is_cell_in_grid(-1, 0))
	assert_false(grid.is_cell_in_grid(8, 0))
	assert_false(grid.is_cell_in_grid(0, 8))

func test_is_cell_free_initially_true():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	assert_true(grid.is_cell_free(3, 3))
	assert_true(grid.is_cell_free(0, 0))
	assert_false(grid.is_cell_free(-1, -1))

func test_place_1x1_marks_cell_occupied():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	var res = grid.place_building(&"farm_human_r3_c5", &"farm_human", 3, 5, 1, 1)
	assert_true(res)
	
	assert_false(grid.is_cell_free(3, 5))
	assert_true(grid.is_cell_free(3, 4))
	assert_true(grid.is_cell_free(4, 5))
	assert_eq(grid.get_slot_at(3, 5), &"farm_human_r3_c5")

func test_place_2x2_marks_4_cells():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	var res = grid.place_building(&"hq", &"hq_human", 3, 3, 2, 2)
	assert_true(res)
	
	assert_false(grid.is_cell_free(3, 3))
	assert_false(grid.is_cell_free(3, 4))
	assert_false(grid.is_cell_free(4, 3))
	assert_false(grid.is_cell_free(4, 4))
	
	assert_true(grid.is_cell_free(2, 3))
	assert_true(grid.is_cell_free(3, 5))

func test_can_place_collision_detection():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	grid.place_building(&"hq", &"hq_human", 3, 3, 2, 2)
	
	assert_false(grid.can_place(4, 4, 1, 1))
	assert_false(grid.can_place(2, 3, 2, 2))
	assert_true(grid.can_place(1, 1, 2, 2))

func test_can_place_out_of_bounds():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	assert_false(grid.can_place(7, 7, 2, 2))
	assert_true(grid.can_place(6, 6, 2, 2))

func test_remove_building_frees_cells():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	grid.place_building(&"hq", &"hq_human", 3, 3, 2, 2)
	grid.remove_building(&"hq")
	
	assert_true(grid.is_cell_free(3, 3))
	assert_true(grid.is_cell_free(4, 4))
	assert_eq(grid.get_slot_at(3, 3), &"")

func test_generate_slot_id_format():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	assert_eq(grid.generate_slot_id(&"hq", 3, 3), &"hq")
	assert_eq(grid.generate_slot_id(&"farm_human", 3, 5), &"farm_human_r3_c5")

func test_to_dict_from_dict_round_trip():
	var grid = BaseCampGrid.new()
	add_child_autofree(grid)
	
	grid.place_building(&"hq", &"hq_human", 3, 3, 2, 2)
	grid.place_building(&"farm_human_r1_c1", &"farm_human", 1, 1, 1, 1)
	
	var data = grid.to_dict()
	grid.clear_grid()
	assert_true(grid.is_cell_free(3, 3))
	assert_true(grid.is_cell_free(1, 1))
	
	grid.from_dict(data)
	assert_false(grid.is_cell_free(3, 3))
	assert_false(grid.is_cell_free(4, 4))
	assert_false(grid.is_cell_free(1, 1))
	assert_eq(grid.get_slot_at(1, 1), &"farm_human_r1_c1")
