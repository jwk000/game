extends GutTest
##
## Tests for MovementController (T100.6).
##
## Strategy: MovementController has internal path state. We test the public API:
##   - compute_velocity returns ZERO with no target
##   - compute_velocity returns ZERO with target == self_pos (boids force ~0)
##   - compute_velocity returns roughly toward target when far away
##   - reset clears path state
##   - With tmap+pathfinder: builds a path, advances cursor, repaths on goal change
##

var ctrl: MovementController
var tmap: TerrainMap
var pf: HexPathfinder
var boids: BoidsSteering


func before_each() -> void:
	ctrl = MovementController.new()
	tmap = TerrainMap.new(30, 30)
	pf = HexPathfinder.new()
	boids = BoidsSteering.new()


func after_each() -> void:
	ctrl = null
	tmap = null
	pf = null
	boids = null


# ─── Basic Behavior ─────────────────────────────────────────────────────────

func test_no_target_yields_zero_velocity() -> void:
	var v: Vector2 = ctrl.compute_velocity(
		Vector2.ZERO, Vector2.ZERO, null,
		200.0, 0.016, tmap, pf, boids,
		GameEnums.MoveType.GROUND, [], [])
	assert_eq(v, Vector2.ZERO, "Null target → zero velocity")


func test_far_target_yields_velocity_toward_goal() -> void:
	# Self at (100, 100), target at (500, 100). Velocity should point roughly +X.
	# v0.0.5: compute_velocity now eases toward desired velocity instead of
	# snapping; assert the DIRECTION (sign + dominance) rather than absolute
	# magnitude — the latter would now require many ticks to reach.
	var v: Vector2 = ctrl.compute_velocity(
		Vector2(100.0, 100.0), Vector2.ZERO, Vector2(500.0, 100.0),
		200.0, 0.016, tmap, pf, boids,
		GameEnums.MoveType.GROUND, [], [])
	assert_gt(v.x, 0.0, "Velocity has +X component (vx=%.1f)" % v.x)
	# After many ticks magnitude should approach move_speed. Simulate that
	# by calling repeatedly with the prior velocity.
	for _i in 60:
		v = ctrl.compute_velocity(
			Vector2(100.0, 100.0), v, Vector2(500.0, 100.0),
			200.0, 0.016, tmap, pf, boids,
			GameEnums.MoveType.GROUND, [], [])
	assert_almost_eq(v.length(), 200.0, 5.0,
		"Velocity magnitude approaches move_speed after settling (got %.1f)" % v.length())


func test_no_tmap_falls_back_to_direct_seek() -> void:
	# tmap=null forces direct seek path inside compute_velocity.
	var v: Vector2 = ctrl.compute_velocity(
		Vector2.ZERO, Vector2.ZERO, Vector2(300.0, 0.0),
		150.0, 0.016, null, null, boids,
		GameEnums.MoveType.GROUND, [], [])
	# With pure +X seek, no neighbours → boids returns mostly +X force.
	assert_gt(v.x, 0.0, "Falls back to seek toward target")


func test_no_boids_uses_simple_seek() -> void:
	# No boids: function does its own normalize-and-scale.
	# v0.0.5: velocity smoothing eases toward the desired vector. Iterate
	# enough ticks to reach steady state, then assert pure +X seek.
	var v: Vector2 = Vector2.ZERO
	for _i in 60:
		v = ctrl.compute_velocity(
			Vector2.ZERO, v, Vector2(100.0, 0.0),
			150.0, 0.016, null, null, null,
			GameEnums.MoveType.GROUND, [], [])
	assert_almost_eq(v.x, 150.0, 0.5, "Direct seek along +X (got %.2f)" % v.x)
	assert_almost_eq(v.y, 0.0, 0.01, "No Y component")


# ─── Path Management ────────────────────────────────────────────────────────

func test_path_built_on_first_call_with_tmap() -> void:
	# At hex (0,0) want hex (5,5). Should build a non-empty path.
	# v0.0.5: tile_size unified to HexGrid.DEFAULT_TILE_SIZE so tests stay
	# in sync if the constant changes again.
	var ts: float = HexGrid.DEFAULT_TILE_SIZE
	var goal_pixel: Vector2 = HexGrid.axial_to_pixel_static(Vector2i(5, 5), ts)
	ctrl.compute_velocity(
		Vector2.ZERO, Vector2.ZERO, goal_pixel,
		200.0, 0.016, tmap, pf, boids,
		GameEnums.MoveType.GROUND, [], [])
	assert_gt(ctrl.path.size(), 0, "Path was built (size=%d)" % ctrl.path.size())


func test_reset_clears_path_state() -> void:
	# Build a path first.
	var ts: float = HexGrid.DEFAULT_TILE_SIZE
	var goal_pixel: Vector2 = HexGrid.axial_to_pixel_static(Vector2i(5, 5), ts)
	ctrl.compute_velocity(
		Vector2.ZERO, Vector2.ZERO, goal_pixel,
		200.0, 0.016, tmap, pf, boids,
		GameEnums.MoveType.GROUND, [], [])
	assert_gt(ctrl.path.size(), 0, "Path exists pre-reset")
	# Reset.
	ctrl.reset()
	assert_eq(ctrl.path.size(), 0, "Path cleared after reset")
	assert_eq(ctrl.path_cursor, 0, "Cursor reset to 0")


func test_repath_on_goal_change() -> void:
	# Build path to goal A.
	var ts: float = HexGrid.DEFAULT_TILE_SIZE
	var goal_a: Vector2 = HexGrid.axial_to_pixel_static(Vector2i(5, 5), ts)
	ctrl.compute_velocity(
		Vector2.ZERO, Vector2.ZERO, goal_a,
		200.0, 0.016, tmap, pf, boids,
		GameEnums.MoveType.GROUND, [], [])
	var path_a_size: int = ctrl.path.size()
	var path_a_last: Vector2i = ctrl.path[ctrl.path.size() - 1]

	# Now change to goal B (different hex).
	var goal_b: Vector2 = HexGrid.axial_to_pixel_static(Vector2i(10, 2), ts)
	ctrl.compute_velocity(
		Vector2.ZERO, Vector2.ZERO, goal_b,
		200.0, 0.016, tmap, pf, boids,
		GameEnums.MoveType.GROUND, [], [])
	var path_b_last: Vector2i = ctrl.path[ctrl.path.size() - 1]

	# Last cell of path B should differ from path A — different goals.
	assert_ne(path_a_last, path_b_last,
		"Path repathed: A ended at %s, B ended at %s" % [path_a_last, path_b_last])


func test_path_advances_when_self_close_to_waypoint() -> void:
	# Build a path then teleport close to waypoint 1; cursor should advance.
	var ts: float = HexGrid.DEFAULT_TILE_SIZE
	var goal_pixel: Vector2 = HexGrid.axial_to_pixel_static(Vector2i(5, 0), ts)
	ctrl.compute_velocity(
		Vector2.ZERO, Vector2.ZERO, goal_pixel,
		200.0, 0.016, tmap, pf, boids,
		GameEnums.MoveType.GROUND, [], [])
	if ctrl.path.size() < 2:
		# Path too short; skip test (paths can be 1-cell on degenerate cases).
		assert_true(true, "Path < 2 cells; skipping cursor advancement test")
		return
	var initial_cursor: int = ctrl.path_cursor
	# Move to the cursor's waypoint position (within reach radius).
	var wp_world: Vector2 = HexGrid.axial_to_pixel_static(
		ctrl.path[initial_cursor], ts)
	ctrl.compute_velocity(
		wp_world, Vector2.ZERO, goal_pixel,
		200.0, 0.016, tmap, pf, boids,
		GameEnums.MoveType.GROUND, [], [])
	# Cursor should have advanced (we're at the waypoint).
	assert_gt(ctrl.path_cursor, initial_cursor,
		"Cursor advanced from %d to %d" % [initial_cursor, ctrl.path_cursor])


# ─── Edge Cases ─────────────────────────────────────────────────────────────

func test_unreachable_target_falls_back_to_direct_seek() -> void:
	# Surround goal hex with mountains (impassable for ground).
	for d in HexGrid.NEIGHBOUR_DIRS:
		tmap.set_terrain(Vector2i(15, 15) + d, GameEnums.TerrainType.MOUNTAIN)
	# Goal cell itself impassable too.
	tmap.set_terrain(Vector2i(15, 15), GameEnums.TerrainType.MOUNTAIN)

	var ts: float = HexGrid.DEFAULT_TILE_SIZE
	var goal_pixel: Vector2 = HexGrid.axial_to_pixel_static(Vector2i(15, 15), ts)
	# Self at origin. Should fall back since no path exists.
	var v: Vector2 = ctrl.compute_velocity(
		Vector2.ZERO, Vector2.ZERO, goal_pixel,
		200.0, 0.016, tmap, pf, boids,
		GameEnums.MoveType.GROUND, [], [])
	# Empty path means fallback to direct seek.
	assert_eq(ctrl.path.size(), 0, "No path found (mountain surround)")
	# But velocity should still point toward goal.
	assert_gt(v.length(), 0.0, "Still has velocity via fallback seek")
