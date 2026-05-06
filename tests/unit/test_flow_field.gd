extends GutTest
##
## Tests for FlowField (T100.4).
##
## Coverage:
##   - Generation: empty map, single cell, full grid
##   - Field correctness: every reachable cell points to a neighbour with
##     strictly lower distance (gradient descent property)
##   - Following the field always reaches the goal in finite steps
##   - Terrain costs honored (roads beat hills)
##   - Flying units can cross water that ground cannot
##   - Unreachable cells correctly excluded
##   - Edge cases: goal OOB, goal impassable, null tmap
##

var tmap: TerrainMap
var ff: FlowField


func before_each() -> void:
	# 20×20 grass map for predictable defaults.
	tmap = TerrainMap.new(20, 20)
	ff = FlowField.new()


func after_each() -> void:
	tmap = null
	ff = null


# ─── Generation ─────────────────────────────────────────────────────────────

func test_generate_empty_map_reaches_all_cells() -> void:
	# 20×20 = 400 cells, all grass, all reachable from any cell.
	var count: int = ff.generate(tmap, Vector2i(10, 10), GameEnums.MoveType.GROUND)
	assert_eq(count, 400, "All 400 cells should be reachable on full-grass map")
	assert_eq(ff.goal, Vector2i(10, 10), "Goal stored correctly")
	assert_eq(ff.move_type, GameEnums.MoveType.GROUND, "MoveType stored")


func test_generate_clears_previous_state() -> void:
	# Generate twice with different goals — second should fully replace first.
	ff.generate(tmap, Vector2i(0, 0), GameEnums.MoveType.GROUND)
	var first_count: int = ff.reachable_count()
	assert_gt(first_count, 0, "First generate populated field")

	ff.generate(tmap, Vector2i(15, 15), GameEnums.MoveType.GROUND)
	assert_eq(ff.goal, Vector2i(15, 15), "Goal updated")
	# Distance to old goal should be != 0 (it's no longer the goal).
	assert_gt(ff.distance_to_goal(Vector2i(0, 0)), 0.0,
		"Old goal is no longer at distance 0")


func test_goal_has_zero_distance() -> void:
	ff.generate(tmap, Vector2i(5, 5), GameEnums.MoveType.GROUND)
	assert_eq(ff.distance_to_goal(Vector2i(5, 5)), 0.0,
		"Goal cell has distance 0")


func test_goal_has_flow_but_no_next_step() -> void:
	# By convention next_step(goal) returns goal itself (caller stops there).
	ff.generate(tmap, Vector2i(5, 5), GameEnums.MoveType.GROUND)
	assert_true(ff.has_flow(Vector2i(5, 5)), "Goal has_flow == true")
	assert_eq(ff.next_step(Vector2i(5, 5)), Vector2i(5, 5),
		"next_step(goal) returns goal (sentinel)")


# ─── Edge Cases ─────────────────────────────────────────────────────────────

func test_null_tmap_returns_zero() -> void:
	var count: int = ff.generate(null, Vector2i(5, 5), GameEnums.MoveType.GROUND)
	assert_eq(count, 0, "null tmap → 0 reachable")
	assert_push_error("tmap is null")


func test_oob_goal_returns_zero() -> void:
	var count: int = ff.generate(tmap, Vector2i(100, 100), GameEnums.MoveType.GROUND)
	assert_eq(count, 0, "OOB goal → 0 reachable")


func test_impassable_goal_returns_zero() -> void:
	tmap.set_terrain(Vector2i(5, 5), GameEnums.TerrainType.MOUNTAIN)
	var count: int = ff.generate(tmap, Vector2i(5, 5), GameEnums.MoveType.GROUND)
	assert_eq(count, 0, "Mountain goal for ground → 0 reachable")


func test_flying_can_use_mountain_goal() -> void:
	# Mountains are walkable for flying.
	tmap.set_terrain(Vector2i(5, 5), GameEnums.TerrainType.MOUNTAIN)
	var count: int = ff.generate(tmap, Vector2i(5, 5), GameEnums.MoveType.FLYING)
	assert_gt(count, 0, "Flying can target mountain")


# ─── Gradient Property ──────────────────────────────────────────────────────

func test_every_reachable_cell_has_descending_neighbour() -> void:
	# CORE INVARIANT: for every reachable non-goal cell C, the neighbour
	# next_step(C) has distance STRICTLY LESS than C's distance.
	# Following next_step repeatedly must reach goal in finite steps.
	ff.generate(tmap, Vector2i(10, 10), GameEnums.MoveType.GROUND)
	for cell_v in ff.distances:
		var cell: Vector2i = cell_v
		if cell == ff.goal:
			continue  # Goal has no descending neighbour (it IS the bottom).
		var nxt: Vector2i = ff.next_step(cell)
		var d_cell: float = ff.distance_to_goal(cell)
		var d_next: float = ff.distance_to_goal(nxt)
		assert_lt(d_next, d_cell,
			"Cell %s (dist=%f) → %s (dist=%f) is not strictly descending" % [
				cell, d_cell, nxt, d_next,
			])


func test_following_field_reaches_goal() -> void:
	# Pick a far corner, follow next_step until goal. Must terminate.
	ff.generate(tmap, Vector2i(0, 0), GameEnums.MoveType.GROUND)
	var current: Vector2i = Vector2i(19, 19)
	var steps: int = 0
	var max_steps: int = 100  # Safety bound; hex distance is ~38.
	while current != ff.goal and steps < max_steps:
		assert_true(ff.has_flow(current),
			"Lost flow at %s after %d steps" % [current, steps])
		current = ff.next_step(current)
		steps += 1
	assert_eq(current, ff.goal, "Reached goal by following field")
	assert_lt(steps, max_steps, "Terminated under safety bound (steps=%d)" % steps)


# ─── Terrain Costs ──────────────────────────────────────────────────────────

func test_road_distances_are_lower_than_grass() -> void:
	# Lay a road from (0,5) to (10,5). Distance from (10,5) to goal (0,5)
	# along road should be cheaper than equivalent all-grass distance from
	# (10, 0) which is purely grass at the same hex distance.
	for q in range(0, 11):
		tmap.set_terrain(Vector2i(q, 5), GameEnums.TerrainType.ROAD)

	ff.generate(tmap, Vector2i(0, 5), GameEnums.MoveType.GROUND)
	var d_road: float = ff.distance_to_goal(Vector2i(10, 5))
	var d_grass: float = ff.distance_to_goal(Vector2i(10, 0))
	# Both at hex distance 10 from (0,5); road traversal must be cheaper.
	# Road cost-to-enter = 1/1.3 ≈ 0.77; grass = 1.0. 10 hops × 0.77 ≈ 7.7
	# vs 10 hops × 1.0 = 10.0.
	assert_lt(d_road, d_grass,
		"Road distance (%f) should be < grass distance (%f)" % [d_road, d_grass])


func test_hills_increase_distance() -> void:
	# Set hills along (5, 0..19) — a vertical wall of slow terrain.
	for r in range(0, 20):
		tmap.set_terrain(Vector2i(5, r), GameEnums.TerrainType.HILL)
	ff.generate(tmap, Vector2i(0, 10), GameEnums.MoveType.GROUND)
	# Distance to (10, 10) must traverse hills; should be > all-grass equivalent.
	var with_hills: float = ff.distance_to_goal(Vector2i(10, 10))

	# Reset and generate without hills.
	tmap = TerrainMap.new(20, 20)
	ff.generate(tmap, Vector2i(0, 10), GameEnums.MoveType.GROUND)
	var without_hills: float = ff.distance_to_goal(Vector2i(10, 10))

	assert_gt(with_hills, without_hills,
		"Hill wall (%f) increases distance vs no hills (%f)" % [
			with_hills, without_hills])


# ─── Move Type ──────────────────────────────────────────────────────────────

func test_water_blocks_ground_but_not_flying() -> void:
	# Water wall at q=5, leaving gaps at r=0,1,18,19 so ground CAN detour.
	for r in range(2, 18):
		tmap.set_terrain(Vector2i(5, r), GameEnums.TerrainType.WATER)

	# Ground field.
	var ff_ground: FlowField = FlowField.new()
	ff_ground.generate(tmap, Vector2i(0, 10), GameEnums.MoveType.GROUND)
	var d_ground: float = ff_ground.distance_to_goal(Vector2i(10, 10))

	# Flying field.
	var ff_flying: FlowField = FlowField.new()
	ff_flying.generate(tmap, Vector2i(0, 10), GameEnums.MoveType.FLYING)
	var d_flying: float = ff_flying.distance_to_goal(Vector2i(10, 10))

	assert_gt(d_ground, 0.0, "Ground reachable via detour")
	assert_gt(d_flying, 0.0, "Flying reachable directly")
	assert_lt(d_flying, d_ground,
		"Flying direct (%f) < ground detour (%f)" % [d_flying, d_ground])


func test_unreachable_cell_returns_inf() -> void:
	# Box in (10,10) with mountains so no ground unit can leave/enter.
	# Surround with all 6 hex neighbours blocked.
	for d in HexGrid.NEIGHBOUR_DIRS:
		tmap.set_terrain(Vector2i(10, 10) + d, GameEnums.TerrainType.MOUNTAIN)
	# Goal at (0, 0); (10, 10) is now isolated.
	ff.generate(tmap, Vector2i(0, 0), GameEnums.MoveType.GROUND)
	var d: float = ff.distance_to_goal(Vector2i(10, 10))
	assert_eq(d, INF, "Isolated cell has INF distance")
	assert_false(ff.has_flow(Vector2i(10, 10)), "Isolated cell has no flow")


func test_no_flow_at_unreachable_warns() -> void:
	# Unreachable cells produce push_warning when next_step is called.
	# Surround (10,10) by mountains, generate from (0,0).
	for d in HexGrid.NEIGHBOUR_DIRS:
		tmap.set_terrain(Vector2i(10, 10) + d, GameEnums.TerrainType.MOUNTAIN)
	ff.generate(tmap, Vector2i(0, 0), GameEnums.MoveType.GROUND)
	# We expect a push_warning, but GUT doesn't have assert_push_warning;
	# verify behavior instead: returns Vector2i.ZERO.
	var result: Vector2i = ff.next_step(Vector2i(10, 10))
	assert_eq(result, Vector2i.ZERO,
		"next_step on unreachable cell returns Vector2i.ZERO")


# ─── Performance Sanity ─────────────────────────────────────────────────────

func test_30x30_completes_quickly() -> void:
	# 30×30 = 900 cells. Should complete in well under 1 second.
	var big: TerrainMap = TerrainMap.new(30, 30)
	var ff_big: FlowField = FlowField.new()
	var t0: int = Time.get_ticks_msec()
	var count: int = ff_big.generate(big, Vector2i(15, 15), GameEnums.MoveType.GROUND)
	var elapsed: int = Time.get_ticks_msec() - t0
	assert_eq(count, 900, "All 900 cells reachable")
	assert_lt(elapsed, 500, "30×30 flow field generated in %d ms (budget 500)" % elapsed)


# ─── Determinism ────────────────────────────────────────────────────────────

func test_deterministic_field() -> void:
	# Same inputs → same field.
	var ff_a: FlowField = FlowField.new()
	var ff_b: FlowField = FlowField.new()
	ff_a.generate(tmap, Vector2i(10, 10), GameEnums.MoveType.GROUND)
	ff_b.generate(tmap, Vector2i(10, 10), GameEnums.MoveType.GROUND)
	# Compare distance dictionaries.
	assert_eq(ff_a.reachable_count(), ff_b.reachable_count(), "Same reachable count")
	for cell_v in ff_a.distances:
		var cell: Vector2i = cell_v
		assert_eq(ff_a.distance_to_goal(cell), ff_b.distance_to_goal(cell),
			"Distance differs at %s" % cell)
