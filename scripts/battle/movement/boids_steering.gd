@tool
extends RefCounted
class_name BoidsSteering
##
## BoidsSteering - Stateless steering force calculator (Reynolds boids).
##
## Computes a per-frame `Vector2` steering force for one unit, given:
##   - The unit's own position + velocity
##   - A list of nearby neighbours (positions + velocities)
##   - An optional seek target (e.g. flow-field next-step in world coords)
##   - An optional list of static obstacle positions (e.g. building centers)
##
## Five forces are summed and clamped:
##   1. SEPARATION  — avoid overlap; push away from too-close neighbours
##   2. ALIGNMENT   — match average velocity of nearby allies
##   3. COHESION    — drift toward center of nearby allies
##   4. AVOIDANCE   — push away from static obstacles within range
##   5. SEEK        — pull toward target waypoint
##
## Caller is responsible for:
##   - Finding neighbours within NEIGHBOUR_RADIUS (spatial query / brute force)
##   - Filtering by faction/squad (allies for align/cohesion, all for separation)
##   - Applying the resulting force to velocity (typically: vel += force * dt)
##   - Clamping final velocity to unit's max_speed
##
## Stateless RefCounted: cheap to construct, no allocation per frame if you reuse
## one instance per battle. All work is in `compute()` returning a Vector2.
##
## References:
##   - Reynolds 1987: "Flocks, Herds and Schools" (original boids paper)
##   - https://www.red3d.com/cwr/boids/
##   - https://natureofcode.com/book/chapter-6-autonomous-agents/

# ─── Tunables (defaults; override via setters) ───────────────────────────────

## Radius (in world pixels) for neighbour detection.
## At HexGrid.DEFAULT_TILE_SIZE=32, one hex tile width ≈ 55px.
## Default 140px ≈ 2.5 tiles (covers same-squad + adjacent rivals).
const DEFAULT_NEIGHBOUR_RADIUS: float = 140.0

## Pixels at which separation force is at full strength. Below this, units
## are "too close" and pushed apart hard. Should be < unit collision radius × 2.
const DEFAULT_SEPARATION_RADIUS: float = 28.0

## Maximum length of the returned steering force vector (px/sec/sec).
## Caller will integrate this into velocity.
const DEFAULT_MAX_FORCE: float = 600.0

## How much each force contributes to the sum.
## Tuned for tight melee scrums: separation dominates to prevent overlap,
## alignment + cohesion keep squad shape, seek drives macro movement.
const DEFAULT_WEIGHT_SEPARATION: float = 2.0
const DEFAULT_WEIGHT_ALIGNMENT: float = 1.0
const DEFAULT_WEIGHT_COHESION: float = 0.8
const DEFAULT_WEIGHT_AVOIDANCE: float = 2.5
const DEFAULT_WEIGHT_SEEK: float = 1.5


# ─── Configurable per-instance weights ───────────────────────────────────────

var neighbour_radius: float = DEFAULT_NEIGHBOUR_RADIUS
var separation_radius: float = DEFAULT_SEPARATION_RADIUS
var max_force: float = DEFAULT_MAX_FORCE

var weight_separation: float = DEFAULT_WEIGHT_SEPARATION
var weight_alignment: float = DEFAULT_WEIGHT_ALIGNMENT
var weight_cohesion: float = DEFAULT_WEIGHT_COHESION
var weight_avoidance: float = DEFAULT_WEIGHT_AVOIDANCE
var weight_seek: float = DEFAULT_WEIGHT_SEEK


# ─── Main API ────────────────────────────────────────────────────────────────

## Compute steering force for one unit.
##
## @param self_pos: world position of the unit
## @param self_vel: current velocity (px/sec) of the unit
## @param neighbours: array of {"pos": Vector2, "vel": Vector2} dicts.
##                    Caller pre-filters by radius and faction.
##                    Empty array is fine (no flock forces).
## @param obstacles: array of Vector2 world positions for static obstacles.
##                   Empty is fine. Range check uses neighbour_radius.
## @param seek_target: optional. If non-null, pulls unit toward this point.
##                     Pass null when no waypoint (unit stops/drifts).
##
## @return: a Vector2 steering force, magnitude ≤ max_force.
func compute(
	self_pos: Vector2,
	self_vel: Vector2,
	neighbours: Array,
	obstacles: Array,
	seek_target: Variant = null,
) -> Vector2:
	var f_sep: Vector2 = _separation(self_pos, neighbours)
	var f_ali: Vector2 = _alignment(self_vel, neighbours)
	var f_coh: Vector2 = _cohesion(self_pos, neighbours)
	var f_avo: Vector2 = _avoidance(self_pos, obstacles)
	var f_seek: Vector2 = Vector2.ZERO
	if seek_target != null:
		f_seek = _seek(self_pos, seek_target as Vector2)

	var force: Vector2 = (
		f_sep * weight_separation
		+ f_ali * weight_alignment
		+ f_coh * weight_cohesion
		+ f_avo * weight_avoidance
		+ f_seek * weight_seek
	)

	# Clamp magnitude.
	if force.length() > max_force:
		force = force.normalized() * max_force
	return force


# ─── Individual forces (each returns a unit-magnitude direction) ────────────

## SEPARATION: push away from neighbours that are too close.
## Strength scales inversely with distance — closer = stronger push.
##
## Returns a vector roughly in [0, 1] magnitude (multiplied by weight in compute).
func _separation(self_pos: Vector2, neighbours: Array) -> Vector2:
	if neighbours.is_empty():
		return Vector2.ZERO
	var steer: Vector2 = Vector2.ZERO
	var count: int = 0
	for n in neighbours:
		var n_pos: Vector2 = n["pos"]
		var offset: Vector2 = self_pos - n_pos
		var d: float = offset.length()
		# Skip self / coincident points.
		if d < 0.001:
			continue
		if d > separation_radius:
			continue
		# Inverse-square style: closer pushes harder.
		# Normalize direction, scale by (1 - d/radius) for smooth falloff.
		var falloff: float = 1.0 - (d / separation_radius)
		steer += (offset / d) * falloff
		count += 1
	if count == 0:
		return Vector2.ZERO
	# Average; magnitude already in [0,1] roughly.
	return steer / float(count)


## ALIGNMENT: match average heading of nearby allies.
## Returns a steering force toward the flock's mean velocity direction.
func _alignment(self_vel: Vector2, neighbours: Array) -> Vector2:
	if neighbours.is_empty():
		return Vector2.ZERO
	var avg_vel: Vector2 = Vector2.ZERO
	for n in neighbours:
		avg_vel += n["vel"] as Vector2
	avg_vel = avg_vel / float(neighbours.size())
	# Steering = desired_vel - current_vel. Normalized to keep magnitude bounded.
	var steer: Vector2 = avg_vel - self_vel
	# Cap at unit length so weights work predictably.
	if steer.length() > 1.0:
		steer = steer.normalized()
	return steer


## COHESION: drift toward the center of mass of nearby allies.
## Counteracts excessive separation, keeps squads together.
func _cohesion(self_pos: Vector2, neighbours: Array) -> Vector2:
	if neighbours.is_empty():
		return Vector2.ZERO
	var center: Vector2 = Vector2.ZERO
	for n in neighbours:
		center += n["pos"] as Vector2
	center = center / float(neighbours.size())
	var to_center: Vector2 = center - self_pos
	var dist: float = to_center.length()
	if dist < 0.001:
		return Vector2.ZERO
	# Normalized direction; magnitude fixed at 1.
	return to_center / dist


## AVOIDANCE: push away from static obstacles within neighbour_radius.
## Same falloff as separation but uses neighbour_radius (longer range).
func _avoidance(self_pos: Vector2, obstacles: Array) -> Vector2:
	if obstacles.is_empty():
		return Vector2.ZERO
	var steer: Vector2 = Vector2.ZERO
	var count: int = 0
	for o in obstacles:
		var o_pos: Vector2 = o
		var offset: Vector2 = self_pos - o_pos
		var d: float = offset.length()
		if d < 0.001:
			continue
		if d > neighbour_radius:
			continue
		var falloff: float = 1.0 - (d / neighbour_radius)
		steer += (offset / d) * falloff
		count += 1
	if count == 0:
		return Vector2.ZERO
	return steer / float(count)


## SEEK: pull toward target. Magnitude clamped to 1.
func _seek(self_pos: Vector2, target: Vector2) -> Vector2:
	var to_target: Vector2 = target - self_pos
	var d: float = to_target.length()
	if d < 0.001:
		return Vector2.ZERO
	return to_target / d


# ─── Debug ───────────────────────────────────────────────────────────────────

func _to_string() -> String:
	return "[BoidsSteering r_n=%.0f r_sep=%.0f w=(%.1f,%.1f,%.1f,%.1f,%.1f)]" % [
		neighbour_radius, separation_radius,
		weight_separation, weight_alignment, weight_cohesion,
		weight_avoidance, weight_seek,
	]
