extends GutTest
##
## Tests for BoidsSteering (T100.5).
##
## Strategy: each force is tested in isolation by zeroing all other weights.
## Then combined-force tests verify summation, clamping, and integration
## scenarios (e.g. seek + separation = "approach but don't overlap").
##

var boids: BoidsSteering


func before_each() -> void:
	boids = BoidsSteering.new()


func after_each() -> void:
	boids = null


# Helper: zero all weights except one (named force).
func _isolate(only: String) -> void:
	boids.weight_separation = 0.0
	boids.weight_alignment = 0.0
	boids.weight_cohesion = 0.0
	boids.weight_avoidance = 0.0
	boids.weight_seek = 0.0
	match only:
		"separation":
			boids.weight_separation = 1.0
		"alignment":
			boids.weight_alignment = 1.0
		"cohesion":
			boids.weight_cohesion = 1.0
		"avoidance":
			boids.weight_avoidance = 1.0
		"seek":
			boids.weight_seek = 1.0
		_:
			fail_test("Unknown force: %s" % only)


# Helper: build a neighbour dict.
func _nbr(pos: Vector2, vel: Vector2 = Vector2.ZERO) -> Dictionary:
	return {"pos": pos, "vel": vel}


# ─── No-input cases ──────────────────────────────────────────────────────────

func test_no_inputs_yields_zero_force() -> void:
	var f: Vector2 = boids.compute(Vector2.ZERO, Vector2.ZERO, [], [])
	assert_eq(f, Vector2.ZERO, "No neighbours, no obstacles, no target → 0")


func test_seek_only_pulls_toward_target() -> void:
	_isolate("seek")
	# Self at origin, target at (100, 0). Force should point in +X.
	var f: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, [], [], Vector2(100.0, 0.0))
	assert_almost_eq(f.x, boids.weight_seek, 0.01, "Seek force is along +X")
	assert_almost_eq(f.y, 0.0, 0.01, "No Y component")


func test_seek_at_target_returns_zero() -> void:
	_isolate("seek")
	var f: Vector2 = boids.compute(
		Vector2(50.0, 50.0), Vector2.ZERO, [], [], Vector2(50.0, 50.0))
	assert_eq(f, Vector2.ZERO, "At target → no seek force")


# ─── Separation ──────────────────────────────────────────────────────────────

func test_separation_pushes_away_from_close_neighbour() -> void:
	_isolate("separation")
	# Neighbour at (10, 0), self at origin. Should push toward -X.
	var nbrs: Array = [_nbr(Vector2(10.0, 0.0))]
	var f: Vector2 = boids.compute(Vector2.ZERO, Vector2.ZERO, nbrs, [])
	assert_lt(f.x, 0.0, "Separation pushes self away in -X (force.x=%f)" % f.x)
	assert_almost_eq(f.y, 0.0, 0.01, "No Y component")


func test_separation_falls_off_with_distance() -> void:
	_isolate("separation")
	# Closer neighbour produces larger force.
	var f_close: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, [_nbr(Vector2(5.0, 0.0))], [])
	var f_far: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, [_nbr(Vector2(20.0, 0.0))], [])
	assert_gt(f_close.length(), f_far.length(),
		"Closer (|f|=%.3f) > farther (|f|=%.3f)" % [
			f_close.length(), f_far.length()])


func test_separation_ignores_neighbours_beyond_radius() -> void:
	_isolate("separation")
	# DEFAULT_SEPARATION_RADIUS = 28.0. Place neighbour at 100.
	var f: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, [_nbr(Vector2(100.0, 0.0))], [])
	assert_eq(f, Vector2.ZERO, "Far neighbour beyond separation_radius → 0")


func test_separation_skips_coincident_neighbour() -> void:
	# Defensive: a neighbour at exactly the same position (can happen on spawn)
	# would otherwise produce a NaN. Code should skip.
	_isolate("separation")
	var f: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, [_nbr(Vector2.ZERO)], [])
	assert_eq(f, Vector2.ZERO, "Coincident neighbour skipped (no NaN)")


# ─── Alignment ───────────────────────────────────────────────────────────────

func test_alignment_steers_toward_neighbour_velocity() -> void:
	_isolate("alignment")
	# Neighbour moving in +X at full speed. Self stationary.
	# Steering = avg_vel - self_vel = (100, 0) - (0, 0) = (100, 0), then clamped
	# to unit length → (1, 0). Times weight 1.0 → (1, 0).
	var nbrs: Array = [_nbr(Vector2(50.0, 0.0), Vector2(100.0, 0.0))]
	var f: Vector2 = boids.compute(Vector2.ZERO, Vector2.ZERO, nbrs, [])
	assert_almost_eq(f.x, 1.0, 0.01, "Alignment toward +X")
	assert_almost_eq(f.y, 0.0, 0.01, "No Y component")


func test_alignment_zero_when_velocity_matches() -> void:
	_isolate("alignment")
	# Self and neighbour share velocity.
	var v: Vector2 = Vector2(50.0, 30.0)
	var nbrs: Array = [_nbr(Vector2(20.0, 20.0), v)]
	var f: Vector2 = boids.compute(Vector2.ZERO, v, nbrs, [])
	assert_eq(f, Vector2.ZERO, "Already aligned → 0 force")


# ─── Cohesion ────────────────────────────────────────────────────────────────

func test_cohesion_pulls_toward_neighbour_centroid() -> void:
	_isolate("cohesion")
	# Two neighbours in +X direction. Centroid at (15, 0). Self at origin.
	var nbrs: Array = [
		_nbr(Vector2(10.0, 0.0)),
		_nbr(Vector2(20.0, 0.0)),
	]
	var f: Vector2 = boids.compute(Vector2.ZERO, Vector2.ZERO, nbrs, [])
	assert_almost_eq(f.x, 1.0, 0.01, "Cohesion toward +X (normalized)")
	assert_almost_eq(f.y, 0.0, 0.01, "No Y component")


func test_cohesion_no_neighbours_yields_zero() -> void:
	_isolate("cohesion")
	var f: Vector2 = boids.compute(Vector2.ZERO, Vector2.ZERO, [], [])
	assert_eq(f, Vector2.ZERO, "No neighbours → no cohesion")


# ─── Avoidance ───────────────────────────────────────────────────────────────

func test_avoidance_pushes_away_from_obstacle() -> void:
	_isolate("avoidance")
	# Obstacle at (50, 0), within DEFAULT_NEIGHBOUR_RADIUS=140. Push -X.
	var f: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, [], [Vector2(50.0, 0.0)])
	assert_lt(f.x, 0.0, "Avoidance pushes away in -X (f.x=%f)" % f.x)
	assert_almost_eq(f.y, 0.0, 0.01, "No Y component")


func test_avoidance_ignores_far_obstacle() -> void:
	_isolate("avoidance")
	# Obstacle at 200px (beyond neighbour_radius 140).
	var f: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, [], [Vector2(200.0, 0.0)])
	assert_eq(f, Vector2.ZERO, "Far obstacle → 0 avoidance")


# ─── Combined / Integration ──────────────────────────────────────────────────

func test_force_clamped_to_max_force() -> void:
	# Stack many close neighbours + far seek target. Force must clamp.
	# Don't isolate — use defaults.
	var nbrs: Array = []
	for i in 8:
		nbrs.append(_nbr(Vector2(5.0 + float(i), 0.0)))
	var f: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, nbrs, [],
		Vector2(10000.0, 0.0))
	assert_lte(f.length(), boids.max_force + 0.01,
		"Force magnitude %.2f ≤ max_force %.2f" % [f.length(), boids.max_force])


func test_seek_plus_separation_balances() -> void:
	# Seek pulls +X, separation pushes -X (close neighbour ahead).
	# Result should be smaller magnitude than seek alone with same target.
	# Defaults: weight_seek=1.5, weight_separation=2.0.
	var target: Vector2 = Vector2(200.0, 0.0)
	# Without separation:
	_isolate("seek")
	var f_seek_only: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, [], [], target)
	# With separation neighbour close ahead:
	boids.weight_separation = 2.0  # restore
	var nbrs: Array = [_nbr(Vector2(15.0, 0.0))]
	var f_combined: Vector2 = boids.compute(
		Vector2.ZERO, Vector2.ZERO, nbrs, [], target)
	# Seek-only is purely +X. Combined still wants +X overall (seek dominates
	# at distance) but with reduced magnitude (or even reversed if very close).
	# Robust assertion: combined.x < seek_only.x (less +X push).
	assert_lt(f_combined.x, f_seek_only.x,
		"Adding separation reduces +X pull (combined.x=%.2f vs seek=%.2f)" % [
			f_combined.x, f_seek_only.x])


func test_default_weights_are_sane() -> void:
	# Sanity: weights are non-negative and finite.
	assert_gte(boids.weight_separation, 0.0)
	assert_gte(boids.weight_alignment, 0.0)
	assert_gte(boids.weight_cohesion, 0.0)
	assert_gte(boids.weight_avoidance, 0.0)
	assert_gte(boids.weight_seek, 0.0)
	assert_gt(boids.max_force, 0.0)
	assert_gt(boids.neighbour_radius, 0.0)
	assert_gt(boids.separation_radius, 0.0)


func test_separation_radius_smaller_than_neighbour_radius() -> void:
	# Design invariant: separation is short-range, neighbour is medium-range.
	assert_lt(boids.separation_radius, boids.neighbour_radius,
		"separation_radius (%.0f) < neighbour_radius (%.0f)" % [
			boids.separation_radius, boids.neighbour_radius])


# ─── Edge / Defensive ────────────────────────────────────────────────────────

func test_seek_target_null_works() -> void:
	# Passing null seek_target should not crash and produce no seek force.
	_isolate("seek")
	var f: Vector2 = boids.compute(Vector2.ZERO, Vector2.ZERO, [], [], null)
	assert_eq(f, Vector2.ZERO, "Null target → no seek force")


func test_many_neighbours_and_obstacles_perf() -> void:
	# 100 neighbours + 50 obstacles in one call. Should be < 5ms.
	var nbrs: Array = []
	for i in 100:
		nbrs.append(_nbr(
			Vector2(randf_range(-200, 200), randf_range(-200, 200)),
			Vector2(randf_range(-50, 50), randf_range(-50, 50))))
	var obs: Array = []
	for i in 50:
		obs.append(Vector2(randf_range(-200, 200), randf_range(-200, 200)))
	var t0: int = Time.get_ticks_usec()
	for _i in 100:  # 100 calls = simulating one frame for 100 units.
		var _f: Vector2 = boids.compute(
			Vector2.ZERO, Vector2(50.0, 0.0), nbrs, obs, Vector2(500.0, 500.0))
	var elapsed_us: int = Time.get_ticks_usec() - t0
	# 100 calls × 100 nbrs × 50 obs = ~15k ops. Should easily fit in 50ms.
	assert_lt(elapsed_us, 50_000,
		"100 boids calls with 100 nbrs each took %.1f ms (budget 50)" % [
			float(elapsed_us) / 1000.0])
