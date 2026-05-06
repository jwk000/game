extends GutTest
##
## Unit tests for HexPathfinder (T100.3).
## Run: godot --headless -s addons/gut/gut_cmdln.gd -gdir=res://tests/unit -gexit
##
## A* on hex TerrainMap with terrain-aware costs.

var tmap: TerrainMap
var pf: HexPathfinder


func before_each() -> void:
	tmap = TerrainMap.new(20, 20)  # Smaller map for fast tests
	pf = HexPathfinder.new()


# ─── Trivial Cases ───────────────────────────────────────────────────────────

func test_path_to_self_returns_single_point() -> void:
	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(5, 5), Vector2i(5, 5), GameEnums.MoveType.GROUND)
	assert_eq(p.size(), 1)
	assert_eq(p[0], Vector2i(5, 5))


func test_path_to_neighbour_returns_two_points() -> void:
	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(5, 5), Vector2i(6, 5), GameEnums.MoveType.GROUND)
	assert_eq(p.size(), 2)
	assert_eq(p[0], Vector2i(5, 5))
	assert_eq(p[1], Vector2i(6, 5))


func test_path_endpoints_match() -> void:
	var start: Vector2i = Vector2i(2, 3)
	var goal: Vector2i = Vector2i(15, 12)
	var p: Array[Vector2i] = pf.find_path(tmap, start, goal, GameEnums.MoveType.GROUND)
	assert_gt(p.size(), 0, "Should find path on open map")
	assert_eq(p[0], start, "Path must start at start")
	assert_eq(p[-1], goal, "Path must end at goal")


# ─── Path Validity ───────────────────────────────────────────────────────────

func test_path_cells_are_consecutive() -> void:
	# Each pair of consecutive cells in path must be hex-adjacent.
	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(0, 0), Vector2i(10, 5), GameEnums.MoveType.GROUND)
	var grid := HexGrid.new()
	for i in range(1, p.size()):
		assert_eq(grid.distance(p[i - 1], p[i]), 1,
			"Cells %s and %s not adjacent (dist=%d)" % [
				p[i - 1], p[i], grid.distance(p[i - 1], p[i])])


func test_path_length_at_least_distance() -> void:
	# Path length (steps) must be >= hex distance (no shortcut on hex grid).
	var grid := HexGrid.new()
	var start: Vector2i = Vector2i(2, 2)
	var goal: Vector2i = Vector2i(15, 15)
	var p: Array[Vector2i] = pf.find_path(tmap, start, goal, GameEnums.MoveType.GROUND)
	assert_gte(p.size() - 1, grid.distance(start, goal),
		"Path step count must be >= hex distance")


func test_path_length_optimal_on_open_map() -> void:
	# On all-grass, A* should find exact-distance path.
	var grid := HexGrid.new()
	var start: Vector2i = Vector2i(2, 2)
	var goal: Vector2i = Vector2i(8, 5)
	var d: int = grid.distance(start, goal)
	var p: Array[Vector2i] = pf.find_path(tmap, start, goal, GameEnums.MoveType.GROUND)
	assert_eq(p.size() - 1, d,
		"On open grass, path steps should equal hex distance")


# ─── Obstacles & Walls ───────────────────────────────────────────────────────

func test_avoids_water_for_ground() -> void:
	# Place a water wall between start and goal, with a gap so detour is possible.
	# Wall at q=5, rows 2..17. Gap at rows 0,1,18,19.
	for r in range(2, 18):
		tmap.set_terrain(Vector2i(5, r), GameEnums.TerrainType.WATER)
	# Start at q=2, goal at q=10 — ground unit must detour through r<2 or r>=18.
	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 5), Vector2i(10, 5), GameEnums.MoveType.GROUND)
	assert_gt(p.size(), 0, "Must find detour around water (gap at rows 0,1,18,19)")
	# Verify no cell on the path is water.
	for c in p:
		assert_ne(tmap.get_terrain(c), GameEnums.TerrainType.WATER,
			"Ground path crosses water at %s" % c)


func test_flying_can_cross_water() -> void:
	# Same setup, but flying unit takes the direct path.
	for r in range(2, 18):
		tmap.set_terrain(Vector2i(5, r), GameEnums.TerrainType.WATER)
	var p_ground: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 5), Vector2i(10, 5), GameEnums.MoveType.GROUND)
	var p_flying: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 5), Vector2i(10, 5), GameEnums.MoveType.FLYING)
	assert_gt(p_ground.size(), 0, "Ground should find detour")
	assert_gt(p_flying.size(), 0, "Flying should find direct path")
	assert_lt(p_flying.size(), p_ground.size(),
		"Flying (size=%d) should find shorter path through water than ground detour (size=%d)" % [
			p_flying.size(), p_ground.size()])


func test_unreachable_returns_empty() -> void:
	# Wall off the goal completely with mountains.
	for dir in HexGrid.NEIGHBOUR_DIRS:
		tmap.set_terrain(Vector2i(10, 10) + dir, GameEnums.TerrainType.MOUNTAIN)
	# Goal itself is grass, but every neighbour is mountain → unreachable for ground.
	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 2), Vector2i(10, 10), GameEnums.MoveType.GROUND)
	assert_eq(p.size(), 0, "Walled-off goal should be unreachable")


func test_goal_unwalkable_returns_empty() -> void:
	# Goal cell itself is impassable.
	tmap.set_terrain(Vector2i(10, 10), GameEnums.TerrainType.MOUNTAIN)
	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 2), Vector2i(10, 10), GameEnums.MoveType.GROUND)
	assert_eq(p.size(), 0, "Path to impassable goal should be empty")


func test_start_unwalkable_returns_empty() -> void:
	tmap.set_terrain(Vector2i(2, 2), GameEnums.TerrainType.MOUNTAIN)
	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 2), Vector2i(10, 10), GameEnums.MoveType.GROUND)
	assert_eq(p.size(), 0, "Path from impassable start should be empty")


func test_oob_start_returns_empty() -> void:
	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(-5, -5), Vector2i(10, 10), GameEnums.MoveType.GROUND)
	assert_eq(p.size(), 0)


func test_oob_goal_returns_empty() -> void:
	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 2), Vector2i(100, 100), GameEnums.MoveType.GROUND)
	assert_eq(p.size(), 0)


func test_null_tmap_returns_empty() -> void:
	# Defensive: caller passing null shouldn't crash.
	var p: Array[Vector2i] = pf.find_path(
		null, Vector2i(0, 0), Vector2i(5, 5), GameEnums.MoveType.GROUND)
	assert_eq(p.size(), 0)
	assert_push_error("tmap is null")


# ─── Terrain Cost Optimization ───────────────────────────────────────────────

func test_prefers_road_over_grass() -> void:
	# Set up a forced choice between two paths of identical hex distance:
	#   Direct: 5 hills (cost 5/0.6 = 8.33)
	#   Detour: 5 roads adjacent (cost 5/1.3 = 3.85)
	# The road must be at hex-distance 5 from start to goal as well.
	# Map start=(2,5), goal=(7,5). Distance = 5.
	# Direct row r=5: hills at q=2..7.
	for q in range(2, 8):
		tmap.set_terrain(Vector2i(q, 5), GameEnums.TerrainType.HILL)
	# Detour row r=4 (1 row above): roads from q=2..7. Same hex distance 5.
	# But wait — the path has to ENTER and EXIT row 4 too, costing extra.
	# Let's make the detour really attractive: road tiles around start/goal too.
	tmap.set_terrain(Vector2i(2, 4), GameEnums.TerrainType.ROAD)
	tmap.set_terrain(Vector2i(3, 4), GameEnums.TerrainType.ROAD)
	tmap.set_terrain(Vector2i(4, 4), GameEnums.TerrainType.ROAD)
	tmap.set_terrain(Vector2i(5, 4), GameEnums.TerrainType.ROAD)
	tmap.set_terrain(Vector2i(6, 4), GameEnums.TerrainType.ROAD)
	tmap.set_terrain(Vector2i(7, 4), GameEnums.TerrainType.ROAD)
	# Start (2,5) → up to (2,4) [grass-cost-1] is actually wait, (2,4) is road now.
	# So path: (2,5) → (2,4)[road] → (3,4)[road] → ... → (7,4)[road] → (7,5)[hill].
	# Cost: 6×0.77 + 1.67 = 4.62 + 1.67 = 6.29 vs 6×1.67 = 10.0 direct. Road wins.

	var p: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 5), Vector2i(7, 5), GameEnums.MoveType.GROUND)
	# Verify the path uses some road tiles.
	var road_tiles: int = 0
	for c in p:
		if tmap.get_terrain(c) == GameEnums.TerrainType.ROAD:
			road_tiles += 1
	# We expect the path to leverage the road.
	assert_gt(road_tiles, 0,
		"Path should use road detour to avoid hills. Path was: " + str(p))


func test_path_cost_through_hills_higher_than_grass() -> void:
	# Two paths of same step count; one through hills should cost more.
	var grass_path: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(0, 0), Vector2i(5, 0), GameEnums.MoveType.GROUND)
	var grass_cost: float = pf.path_cost(tmap, grass_path, GameEnums.MoveType.GROUND)
	# Now make those cells hills.
	for q in range(0, 6):
		tmap.set_terrain(Vector2i(q, 0), GameEnums.TerrainType.HILL)
	var hill_path: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(0, 0), Vector2i(5, 0), GameEnums.MoveType.GROUND)
	var hill_cost: float = pf.path_cost(tmap, hill_path, GameEnums.MoveType.GROUND)
	# Hill cost (5/0.6 ≈ 8.33) > grass cost (5.0).
	assert_gt(hill_cost, grass_cost,
		"Hill path cost (%.2f) should exceed grass path cost (%.2f)" % [hill_cost, grass_cost])


# ─── Path Cost Helper ────────────────────────────────────────────────────────

func test_path_cost_empty_path_is_zero() -> void:
	var empty: Array[Vector2i] = []
	assert_eq(pf.path_cost(tmap, empty, GameEnums.MoveType.GROUND), 0.0)


func test_path_cost_single_cell_is_zero() -> void:
	var single: Array[Vector2i] = [Vector2i(5, 5)]
	assert_eq(pf.path_cost(tmap, single, GameEnums.MoveType.GROUND), 0.0)


func test_path_cost_grass_is_step_count() -> void:
	# 5 steps on grass = 5.0 cost.
	var path: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0),
		Vector2i(3, 0), Vector2i(4, 0), Vector2i(5, 0),
	]
	assert_almost_eq(
		pf.path_cost(tmap, path, GameEnums.MoveType.GROUND),
		5.0, 0.001,
		"5 grass steps should cost 5.0")


# ─── Determinism ─────────────────────────────────────────────────────────────

func test_same_inputs_yield_same_path() -> void:
	# Determinism is critical for save/load reproducibility.
	var p1: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 3), Vector2i(15, 12), GameEnums.MoveType.GROUND)
	var p2: Array[Vector2i] = pf.find_path(
		tmap, Vector2i(2, 3), Vector2i(15, 12), GameEnums.MoveType.GROUND)
	assert_eq(p1, p2, "Same start/goal/map should produce identical path")


# ─── Performance Sanity ──────────────────────────────────────────────────────

func test_full_30x30_path_completes() -> void:
	# Worst-case-ish: corner-to-corner on 30×30 map. Should finish well under
	# MAX_NODES_VISITED.
	var big_map := TerrainMap.new(30, 30)
	var p: Array[Vector2i] = pf.find_path(
		big_map, Vector2i(0, 0), Vector2i(29, 29), GameEnums.MoveType.GROUND)
	assert_gt(p.size(), 0, "30×30 corner-to-corner must succeed")
	# Should be no more than 30+29=59 steps on a parallelogram grid.
	assert_lte(p.size(), 60,
		"Path size %d exceeds reasonable corner-to-corner limit" % p.size())
