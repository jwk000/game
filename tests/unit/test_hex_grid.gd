extends GutTest
##
## Unit tests for HexGrid (T100.1).
## Run: godot --headless -s addons/gut/gut_cmdln.gd -gdir=res://tests/unit -gexit
##
## Reference: https://www.redblobgames.com/grids/hexagons/

var grid: HexGrid


func before_each() -> void:
	grid = HexGrid.new(32.0)


# ─── Coordinate Conversion ───────────────────────────────────────────────────

func test_origin_axial_to_pixel_is_zero() -> void:
	# (0, 0) hex must sit at world origin.
	var p: Vector2 = grid.axial_to_pixel(Vector2i(0, 0))
	assert_almost_eq(p.x, 0.0, 0.001)
	assert_almost_eq(p.y, 0.0, 0.001)


func test_pixel_to_axial_at_origin_returns_zero() -> void:
	var c: Vector2i = grid.pixel_to_axial(Vector2(0.0, 0.0))
	assert_eq(c, Vector2i(0, 0))


func test_axial_to_pixel_to_axial_roundtrips() -> void:
	# Defensive: round-trip must be lossless for any integer axial.
	for q in range(-5, 6):
		for r in range(-5, 6):
			var src: Vector2i = Vector2i(q, r)
			var px: Vector2 = grid.axial_to_pixel(src)
			var dst: Vector2i = grid.pixel_to_axial(px)
			assert_eq(dst, src,
				"Roundtrip failed at %s -> %s -> %s" % [src, px, dst])


func test_neighbour_pixel_distance_matches_tile_size() -> void:
	# Two adjacent hexes should be exactly 64px apart (tile_size * 2 for
	# pointy-top corner-to-corner, or sqrt(3)*tile_size for flat-side, depending
	# on direction). For E neighbour: distance is sqrt(3)*tile_size = ~55.4px.
	var origin_px: Vector2 = grid.axial_to_pixel(Vector2i(0, 0))
	var east_px: Vector2 = grid.axial_to_pixel(Vector2i(1, 0))
	var d: float = origin_px.distance_to(east_px)
	assert_almost_eq(d, grid.SQRT_3 * grid.tile_size, 0.01,
		"E neighbour pixel distance should be sqrt(3)*size")


# ─── Distance ────────────────────────────────────────────────────────────────

func test_distance_to_self_is_zero() -> void:
	assert_eq(grid.distance(Vector2i(3, 4), Vector2i(3, 4)), 0)


func test_distance_to_neighbour_is_one() -> void:
	for dir in HexGrid.NEIGHBOUR_DIRS:
		assert_eq(grid.distance(Vector2i(0, 0), dir), 1,
			"Distance to neighbour %s should be 1" % dir)


func test_distance_is_symmetric() -> void:
	var a: Vector2i = Vector2i(2, -3)
	var b: Vector2i = Vector2i(-1, 5)
	assert_eq(grid.distance(a, b), grid.distance(b, a))


func test_distance_known_cases() -> void:
	# Hand-verified cases from redblobgames examples.
	assert_eq(grid.distance(Vector2i(0, 0), Vector2i(3, -2)), 3)
	assert_eq(grid.distance(Vector2i(0, 0), Vector2i(3, 0)), 3)
	assert_eq(grid.distance(Vector2i(0, 0), Vector2i(0, 5)), 5)
	assert_eq(grid.distance(Vector2i(-2, 1), Vector2i(2, -1)), 4)


# ─── Neighbours ──────────────────────────────────────────────────────────────

func test_neighbours_returns_six_unique_hexes() -> void:
	var n: Array[Vector2i] = grid.neighbours(Vector2i(0, 0))
	assert_eq(n.size(), 6, "Hex must have exactly 6 neighbours")
	# All distinct.
	var seen: Dictionary = {}
	for c in n:
		assert_false(seen.has(c), "Duplicate neighbour: %s" % c)
		seen[c] = true


func test_all_neighbours_at_distance_one() -> void:
	var center: Vector2i = Vector2i(5, -3)
	for n in grid.neighbours(center):
		assert_eq(grid.distance(center, n), 1,
			"Neighbour %s should be at distance 1 from %s" % [n, center])


func test_neighbour_index_wraps() -> void:
	# Defensive: any int input to neighbour(i) should give a valid result.
	var n0: Vector2i = grid.neighbour(Vector2i(0, 0), 0)
	var n6: Vector2i = grid.neighbour(Vector2i(0, 0), 6)
	var n_neg1: Vector2i = grid.neighbour(Vector2i(0, 0), -1)
	assert_eq(n0, n6, "neighbour(_, 6) should equal neighbour(_, 0)")
	assert_eq(n_neg1, grid.neighbour(Vector2i(0, 0), 5),
		"neighbour(_, -1) should equal neighbour(_, 5)")


# ─── Range ───────────────────────────────────────────────────────────────────

func test_range_zero_returns_only_center() -> void:
	var hexes: Array[Vector2i] = grid.range_around(Vector2i(0, 0), 0)
	assert_eq(hexes.size(), 1)
	assert_eq(hexes[0], Vector2i(0, 0))


func test_range_one_returns_seven_hexes() -> void:
	# 1 + 6 = 7 hexes within radius 1 (center + 6 neighbours).
	var hexes: Array[Vector2i] = grid.range_around(Vector2i(0, 0), 1)
	assert_eq(hexes.size(), 7)


func test_range_two_returns_nineteen_hexes() -> void:
	# 1 + 6 + 12 = 19 hexes within radius 2.
	var hexes: Array[Vector2i] = grid.range_around(Vector2i(0, 0), 2)
	assert_eq(hexes.size(), 19)


func test_range_three_count() -> void:
	# 1 + 6 + 12 + 18 = 37 hexes within radius 3.
	var hexes: Array[Vector2i] = grid.range_around(Vector2i(0, 0), 3)
	assert_eq(hexes.size(), 37)


func test_range_negative_returns_empty() -> void:
	# Defensive: negative radius is invalid; return empty rather than crash.
	var hexes: Array[Vector2i] = grid.range_around(Vector2i(5, 5), -1)
	assert_eq(hexes.size(), 0)


func test_all_in_range_within_distance() -> void:
	# Every hex returned by range_around(c, k) must satisfy distance(c, x) <= k.
	var center: Vector2i = Vector2i(2, 1)
	var k: int = 3
	for h in grid.range_around(center, k):
		assert_lte(grid.distance(center, h), k,
			"Hex %s in range(%d) but distance is %d" % [h, k, grid.distance(center, h)])


# ─── Ring ────────────────────────────────────────────────────────────────────

func test_ring_zero_returns_only_center() -> void:
	# Edge case: ring of radius 0 = just the center hex.
	var hexes: Array[Vector2i] = grid.ring(Vector2i(0, 0), 0)
	assert_eq(hexes.size(), 1)


func test_ring_one_returns_six_hexes() -> void:
	var hexes: Array[Vector2i] = grid.ring(Vector2i(0, 0), 1)
	assert_eq(hexes.size(), 6)


func test_ring_two_returns_twelve_hexes() -> void:
	var hexes: Array[Vector2i] = grid.ring(Vector2i(0, 0), 2)
	assert_eq(hexes.size(), 12)


func test_ring_three_returns_eighteen_hexes() -> void:
	var hexes: Array[Vector2i] = grid.ring(Vector2i(0, 0), 3)
	assert_eq(hexes.size(), 18)


func test_all_in_ring_at_exact_distance() -> void:
	var center: Vector2i = Vector2i(-3, 7)
	var radius: int = 4
	for h in grid.ring(center, radius):
		assert_eq(grid.distance(center, h), radius,
			"Hex %s in ring(%d) should be at distance %d, got %d" % [
				h, radius, radius, grid.distance(center, h)])


# ─── Line ────────────────────────────────────────────────────────────────────

func test_line_to_self_returns_single_point() -> void:
	var pts: Array[Vector2i] = grid.line(Vector2i(3, 3), Vector2i(3, 3))
	assert_eq(pts.size(), 1)
	assert_eq(pts[0], Vector2i(3, 3))


func test_line_endpoints_are_correct() -> void:
	var a: Vector2i = Vector2i(0, 0)
	var b: Vector2i = Vector2i(5, -2)
	var pts: Array[Vector2i] = grid.line(a, b)
	assert_eq(pts[0], a, "First point must be start")
	assert_eq(pts[-1], b, "Last point must be end")


func test_line_length_equals_distance_plus_one() -> void:
	# Default: steps = distance(a, b), so result has distance+1 points.
	var a: Vector2i = Vector2i(0, 0)
	var b: Vector2i = Vector2i(4, 1)
	var d: int = grid.distance(a, b)
	var pts: Array[Vector2i] = grid.line(a, b)
	assert_eq(pts.size(), d + 1)


func test_line_consecutive_points_are_adjacent() -> void:
	# Each step in the line must move at most 1 hex.
	var pts: Array[Vector2i] = grid.line(Vector2i(0, 0), Vector2i(6, -3))
	for i in range(1, pts.size()):
		var d: int = grid.distance(pts[i - 1], pts[i])
		assert_lte(d, 1, "Line jumped from %s to %s (distance %d > 1)" % [
			pts[i - 1], pts[i], d])


# ─── Construction Edge Cases ─────────────────────────────────────────────────

func test_zero_size_falls_back_to_default() -> void:
	# Defensive: invalid size shouldn't crash. Should warn + fall back.
	# We expect exactly one push_error from HexGrid._init.
	var bad: HexGrid = HexGrid.new(0.0)
	assert_eq(bad.tile_size, HexGrid.DEFAULT_TILE_SIZE)
	assert_push_error("tile_size must be > 0",
		"Constructor should push_error on invalid size")


func test_negative_size_falls_back_to_default() -> void:
	var bad: HexGrid = HexGrid.new(-5.0)
	assert_eq(bad.tile_size, HexGrid.DEFAULT_TILE_SIZE)
	assert_push_error("tile_size must be > 0")


func test_custom_tile_size_persists() -> void:
	var g: HexGrid = HexGrid.new(64.0)
	assert_eq(g.tile_size, 64.0)
