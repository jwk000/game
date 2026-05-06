@tool
extends RefCounted
class_name MovementController
##
## MovementController - Per-unit movement state machine.
##
## Owns:
##   - Current path (Array[Vector2i] of hex coords from A*)
##   - Path cursor (next waypoint index)
##   - Repath timer (seconds since last A* call)
##   - World-coord seek target (current waypoint center)
##
## Per-frame `compute_velocity()` returns a Vector2 in pixels/sec given:
##   - self_pos (world)
##   - target_pos (world, e.g. enemy position) -- nullable
##   - move_speed (px/sec)
##   - dt
##   - tmap, boids, neighbours, obstacles  (all from BattleScene context)
##
## Behavior:
##   - No target: returns Vector2.ZERO
##   - No tmap: degrades to straight-line seek + boids (same as M0 with collision)
##   - With tmap: computes A* path on first call & after repath_interval,
##     follows waypoints, blends path-seek + boids forces

# ─── Configuration ───────────────────────────────────────────────────────────

## How often to recompute A* path (seconds). Repathing on every frame is wasteful;
## stale paths are cheap. 0.5s = good balance for 32-unit battles.
const REPATH_INTERVAL: float = 0.5

## Distance at which we consider a waypoint "reached" and advance to the next.
## Fraction of a tile (px). Smaller = jittery, larger = cuts corners.
const WAYPOINT_REACH_PX: float = 16.0

## How aggressively to follow path direction vs honor boids. 1.0 = pure boids,
## but path direction is included via boids' seek_target. We don't blend
## externally; boids does it internally with weight_seek.
##
## (Field present for future tuning if needed.)
const PATH_VS_BOIDS: float = 1.0

## Velocity smoothing factor (1/sec). Higher = snappier response, lower = more
## inertia. v0.0.5 added this to kill the "jitter" caused by boids forces
## flipping direction frame-to-frame in tight scrums.
##
## Tuning rationale: at 8.0 the unit reaches ~99% of desired velocity in
## ~0.6s — fast enough to feel responsive on direction changes, slow enough
## that single-frame boids spikes get absorbed. Tuned against 5v5 scrum
## footage with melee units bouncing between separation/cohesion forces.
const VELOCITY_SMOOTHING: float = 8.0


# ─── State (per unit) ────────────────────────────────────────────────────────

## Current path in hex coords (Array of Vector2i). Empty = no path.
var path: Array[Vector2i] = []

## Next waypoint index. Always 0..path.size()-1.
var path_cursor: int = 0

## Time since last repath (seconds).
var _repath_timer: float = 99.0  # Force repath on first call.

## Hex coord of last computed goal — if target moved to a different hex,
## immediate repath instead of waiting for timer.
var _last_goal_hex: Vector2i = Vector2i(-9999, -9999)


# ─── Main API ────────────────────────────────────────────────────────────────

## Compute the velocity vector for this frame.
##
## Returns Vector2.ZERO if no target. Caller assigns to CharacterBody2D.velocity
## and calls move_and_slide().
##
## `world_origin` is the world-space pixel position of axial coord (0, 0) on
## the TerrainMap. Used to translate between unit world positions and hex
## indices. Defaults to Vector2.ZERO so existing tests still work.
func compute_velocity(
	self_pos: Vector2,
	self_vel: Vector2,
	target_pos: Variant,  # Vector2 or null
	move_speed: float,
	dt: float,
	tmap: TerrainMap,
	pathfinder: HexPathfinder,
	boids: BoidsSteering,
	move_type: GameEnums.MoveType,
	neighbours: Array,    # for boids
	obstacles: Array,     # for boids (static, e.g. building positions)
	tile_size: float = HexGrid.DEFAULT_TILE_SIZE,
	world_origin: Vector2 = Vector2.ZERO,
) -> Vector2:
	# No target → stop.
	if target_pos == null:
		path.clear()
		path_cursor = 0
		return Vector2.ZERO

	var tgt: Vector2 = target_pos as Vector2

	# Pick the seek waypoint.
	var seek_pt: Vector2 = tgt
	if tmap != null and pathfinder != null:
		seek_pt = _update_path_and_get_waypoint(
			self_pos, tgt, dt, tmap, pathfinder, move_type, tile_size, world_origin)

	# Compute boids-shaped force toward waypoint, then smooth to current velocity.
	# v0.0.5 fix: previously every frame did `force.normalized() * move_speed`
	# which made the unit teleport between full-speed directions when boids
	# forces flipped (the "jitter" complaint). Now we treat force.normalized()
	# × move_speed as DESIRED velocity and ease current velocity toward it
	# via exponential smoothing (frame-rate independent).
	var desired_vel: Vector2
	if boids != null:
		var force: Vector2 = boids.compute(
			self_pos, self_vel, neighbours, obstacles, seek_pt)
		if force.length() < 0.001:
			desired_vel = Vector2.ZERO
		else:
			desired_vel = force.normalized() * move_speed
	else:
		# No boids: straight seek to waypoint at move_speed.
		var to_wp: Vector2 = seek_pt - self_pos
		if to_wp.length() < 0.001:
			desired_vel = Vector2.ZERO
		else:
			desired_vel = to_wp.normalized() * move_speed

	# Frame-rate independent exponential smoothing.
	# new = lerp(old, target, 1 - exp(-k*dt))  →  approaches `target` with
	# time constant 1/k regardless of dt jitter.
	var t: float = 1.0 - exp(-VELOCITY_SMOOTHING * dt)
	return self_vel.lerp(desired_vel, t)


## Reset state. Call when target changes or unit teleports.
func reset() -> void:
	path.clear()
	path_cursor = 0
	_repath_timer = 99.0
	_last_goal_hex = Vector2i(-9999, -9999)


# ─── Path Management ─────────────────────────────────────────────────────────

## Update the A* path if needed and return the world-coord waypoint to seek.
func _update_path_and_get_waypoint(
	self_pos: Vector2,
	target_pos: Vector2,
	dt: float,
	tmap: TerrainMap,
	pathfinder: HexPathfinder,
	move_type: GameEnums.MoveType,
	tile_size: float,
	world_origin: Vector2 = Vector2.ZERO,
) -> Vector2:
	_repath_timer += dt

	# Convert positions to hex (subtract origin offset first).
	var self_hex: Vector2i = HexGrid.pixel_to_axial_static(
		self_pos - world_origin, tile_size)
	var goal_hex: Vector2i = HexGrid.pixel_to_axial_static(
		target_pos - world_origin, tile_size)

	# Repath if: timer expired, no path yet, or goal moved to a new hex.
	var should_repath: bool = (
		path.is_empty()
		or _repath_timer >= REPATH_INTERVAL
		or goal_hex != _last_goal_hex
	)

	if should_repath:
		path = pathfinder.find_path(tmap, self_hex, goal_hex, move_type)
		path_cursor = 0
		_repath_timer = 0.0
		_last_goal_hex = goal_hex
		# Skip the first cell (it's our current cell — heading to it is wasted).
		if path.size() > 1 and path[0] == self_hex:
			path_cursor = 1

	# If no path could be found, fall back to direct seek to target.
	if path.is_empty():
		return target_pos

	# Advance cursor if we've reached current waypoint.
	while path_cursor < path.size():
		var wp_world: Vector2 = HexGrid.axial_to_pixel_static(
			path[path_cursor], tile_size) + world_origin
		if self_pos.distance_to(wp_world) > WAYPOINT_REACH_PX:
			break
		path_cursor += 1

	# If we've consumed the whole path, seek the final target directly.
	if path_cursor >= path.size():
		return target_pos

	return HexGrid.axial_to_pixel_static(
		path[path_cursor], tile_size) + world_origin


# ─── Debug ───────────────────────────────────────────────────────────────────

func _to_string() -> String:
	return "[MoveCtrl path_len=%d cursor=%d repath_t=%.2f]" % [
		path.size(), path_cursor, _repath_timer]
