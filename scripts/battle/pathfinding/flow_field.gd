@tool
extends RefCounted
class_name FlowField
##
## FlowField - Pre-computed gradient field from a goal across a TerrainMap.
##
## Use case: many units (a squad, a wave) all converging on the same goal.
## A* per unit would compute redundant paths. A flow field is computed
## ONCE for the goal, then every unit just reads `next_step(my_position)`.
##
## Algorithm: Dijkstra from goal (single-source shortest paths). Terrain
## costs are honored just like A*. After the scan, every reachable cell
## stores:
##   - distance: cumulative cost to reach goal from that cell
##   - next_step: the neighbour cell to move toward
##
## Memory: ~16 bytes per cell. 30×30 = 14 KB. One field per (goal, move_type)
## tuple. We do NOT cache fields — caller owns the lifecycle.
##
## Limitations:
##   - Static map only. If terrain changes, regenerate the field.
##   - Single goal. For multi-goal (e.g. "go to nearest base"), use multi-source
##     Dijkstra (planned for T100.5+ if needed).
##   - Doesn't handle moving obstacles (other units). That's Boids' job (T100.5).
##
## Reference:
##   - https://www.redblobgames.com/pathfinding/tower-defense/
##   - https://leifnode.com/2013/12/flow-field-pathfinding/

# ─── State ───────────────────────────────────────────────────────────────────

## Distance from each cell to the goal (cumulative cost).
## Key: Vector2i, Value: float. Missing key = unreachable.
var distances: Dictionary = {}

## next_step[X] = the neighbour cell from X that gets closer to goal.
## Key: Vector2i, Value: Vector2i.
var next_steps: Dictionary = {}

## The goal this field was computed for.
var goal: Vector2i = Vector2i.ZERO

## The move_type this field was computed for. Cached for caller validation.
var move_type: GameEnums.MoveType = GameEnums.MoveType.GROUND


# ─── Generation ──────────────────────────────────────────────────────────────

## Compute the flow field. Clears any existing data.
##
## Returns: number of reachable cells. 0 = goal is itself impassable.
func generate(
	tmap: TerrainMap,
	target: Vector2i,
	mt: GameEnums.MoveType,
) -> int:
	# ── Reset ──
	distances.clear()
	next_steps.clear()
	goal = target
	move_type = mt

	# ── Validation ──
	if tmap == null:
		push_error("FlowField: tmap is null")
		return 0
	if not tmap.is_in_bounds(target):
		push_warning("FlowField: goal %s out of bounds" % target)
		return 0
	if not tmap.is_walkable(target, mt):
		push_warning("FlowField: goal %s not walkable for %s" % [target, mt])
		return 0

	# ── Dijkstra ──
	# Same priority queue pattern as A* but no heuristic (pure cost).
	# We don't need stable insertion order here — distance is unique enough.
	var open_list: Array[Dictionary] = [{"coord": target, "dist": 0.0}]
	distances[target] = 0.0

	while not open_list.is_empty():
		# Pop lowest-distance entry.
		var current_entry: Dictionary = open_list.pop_front()
		var current: Vector2i = current_entry["coord"]
		var current_dist: float = current_entry["dist"]

		# Stale entry check: if we already processed this cell with a lower dist, skip.
		var stored: float = distances.get(current, INF) as float
		if current_dist > stored:
			continue

		# We walk OUTWARD from goal. For each neighbour `n` of `current`:
		# a unit standing on `n` and stepping toward goal would enter `current`,
		# paying the move cost of `current`. So:
		#   dist_from_n_to_goal = dist_from_current_to_goal + cost_to_enter(current)
		for n in tmap.walkable_neighbours(current, mt):
			var step_cost: float = tmap.get_move_cost(current, mt)
			if step_cost == INF:
				continue
			var tentative_dist: float = current_dist + step_cost

			var existing_dist: float = distances.get(n, INF) as float
			if tentative_dist < existing_dist:
				distances[n] = tentative_dist
				# From cell `n`, the next step toward goal is `current`.
				next_steps[n] = current
				_open_insert_sorted(open_list, n, tentative_dist)

	return distances.size()


# ─── Query ───────────────────────────────────────────────────────────────────

## Get the next-step neighbour from `from`. Returns Vector2i.ZERO + warning
## if `from` has no flow (unreachable / not generated).
##
## CONVENTION: caller should check has_flow(from) first if uncertain.
func next_step(from: Vector2i) -> Vector2i:
	if from == goal:
		# Already at goal — caller should detect this and stop moving.
		return goal
	if next_steps.has(from):
		return next_steps[from]
	push_warning("[FlowField] No flow at %s. Did you call generate()?" % from)
	return Vector2i.ZERO


## Is there a valid flow from `from`? True for any reachable cell + the goal.
func has_flow(from: Vector2i) -> bool:
	return from == goal or next_steps.has(from)


## Distance (cumulative cost) from `from` to goal. INF if unreachable.
func distance_to_goal(from: Vector2i) -> float:
	return distances.get(from, INF) as float


## Number of reachable cells (incl. goal). Useful for debug + tests.
func reachable_count() -> int:
	return distances.size()


# ─── Open Set (sorted) ───────────────────────────────────────────────────────

## Insert into open_list maintaining ascending order by dist.
## Same lazy-delete pattern as the A* implementation.
func _open_insert_sorted(open_list: Array[Dictionary], coord: Vector2i, d: float) -> void:
	var entry: Dictionary = {"coord": coord, "dist": d}
	var n: int = open_list.size()
	if n == 0 or d >= (open_list[n - 1]["dist"] as float):
		open_list.append(entry)
		return
	for i in n:
		if (open_list[i]["dist"] as float) > d:
			open_list.insert(i, entry)
			return
	open_list.append(entry)


# ─── Debug ───────────────────────────────────────────────────────────────────

func _to_string() -> String:
	return "[FlowField goal=%s mt=%s reachable=%d]" % [
		goal, GameEnums.MoveType.keys()[move_type], distances.size(),
	]
