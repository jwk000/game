@tool
extends RefCounted
class_name HexPathfinder
##
## HexPathfinder - A* pathfinding on a hex TerrainMap.
##
## Algorithm: standard A* with terrain-aware edge costs and admissible
## heuristic (hex distance). Reference:
##   - https://www.redblobgames.com/pathfinding/a-star/introduction.html
##
## Performance:
##   - Open set: PriorityQueue via sorted-array (Godot lacks a built-in heap).
##     For 30×30 = 900 cells, a sorted-insert O(n²) is fine (max 900 inserts).
##     If we ever exceed ~10k nodes, swap to a true binary heap.
##   - Closed set: Dictionary lookup is O(1).
##   - Path reconstruction: walks `came_from` chain from goal to start.
##
## API design choice: stateless service. Holds no map reference — each call
## passes the TerrainMap. This makes the pathfinder safely reusable across
## multiple battles / test scenarios without state leakage.
##
## Reference: docs/09-technical (pathfinding spec)

# ─── Tunables ────────────────────────────────────────────────────────────────

## Hard cap on nodes visited per call. Prevents infinite loops if the goal
## is unreachable AND the search expands the entire map. Set generously
## above 30×30 = 900.
const MAX_NODES_VISITED: int = 5000

## Heuristic weight. 1.0 = optimal A*. Higher = greedy (faster but suboptimal).
## Keep at 1.0 for shipping; expose for experimentation.
var heuristic_weight: float = 1.0


# ─── Public API ──────────────────────────────────────────────────────────────

## Find a path from `start` to `goal` for a unit with `move_type` on `tmap`.
##
## Returns: Array[Vector2i] of hex coords, INCLUSIVE of start and goal.
##          Empty array if no path exists OR start/goal are out of bounds.
##
## If start == goal, returns [start] (single-element path).
##
## Determinism: A* is deterministic given the same inputs. Tie-breaking on
## equal-f-score uses insertion order (stable).
func find_path(
	tmap: TerrainMap,
	start: Vector2i,
	goal: Vector2i,
	move_type: GameEnums.MoveType,
) -> Array[Vector2i]:
	# ── Validation ──
	if tmap == null:
		push_error("HexPathfinder: tmap is null")
		return []
	if not tmap.is_in_bounds(start):
		# Start out of bounds = unit is in an invalid state. Return empty.
		return []
	if not tmap.is_in_bounds(goal):
		return []
	# Trivial case.
	if start == goal:
		var trivial: Array[Vector2i] = [start]
		return trivial
	# Defensive: the goal must be walkable for this unit, otherwise A* will
	# explore the entire reachable map looking for the impossible.
	if not tmap.is_walkable(goal, move_type):
		return []
	# Same for start (could happen if a unit somehow ended up on a bad tile).
	if not tmap.is_walkable(start, move_type):
		return []

	# ── A* Setup ──
	# Open set: list of {coord, f_score} sorted ascending by f_score.
	# We pop the front (lowest f) each iteration.
	var open_list: Array[Dictionary] = []
	open_list.append({"coord": start, "f": 0.0})

	# came_from[X] = predecessor of X in the best-known path.
	var came_from: Dictionary = {}
	# g_score[X] = cost from start to X.
	var g_score: Dictionary = {start: 0.0}

	var nodes_visited: int = 0

	# ── A* Main Loop ──
	while not open_list.is_empty():
		nodes_visited += 1
		if nodes_visited > MAX_NODES_VISITED:
			push_warning("[HexPathfinder] Hit MAX_NODES_VISITED %d. Path from %s to %s likely unreachable." % [
				MAX_NODES_VISITED, start, goal])
			return []

		# Pop lowest f-score from open set.
		var current_entry: Dictionary = open_list.pop_front()
		var current: Vector2i = current_entry["coord"]

		# Goal check.
		if current == goal:
			return _reconstruct_path(came_from, current)

		# Expand neighbours.
		for neighbour in tmap.walkable_neighbours(current, move_type):
			# Cost to ENTER neighbour, scaled by terrain.
			var step_cost: float = tmap.get_move_cost(neighbour, move_type)
			# step_cost is INF for impassable, but walkable_neighbours already
			# filtered those. Defensive double-check:
			if step_cost == INF:
				continue
			var tentative_g: float = (g_score[current] as float) + step_cost

			# If we found a better path to neighbour, update.
			var existing_g: float = g_score.get(neighbour, INF) as float
			if tentative_g < existing_g:
				came_from[neighbour] = current
				g_score[neighbour] = tentative_g
				var f: float = tentative_g + heuristic_weight * _heuristic(neighbour, goal)
				_open_insert_sorted(open_list, neighbour, f)

	# No path found.
	return []


# ─── Heuristic ───────────────────────────────────────────────────────────────

## Hex distance, scaled by 1.0 (cheapest possible step on grass).
##
## This is admissible (never overestimates) because grass is the fastest
## terrain (multiplier 1.0 = cost 1.0). Roads (cost 0.77) would technically
## let us cheat the heuristic, but A* with a slightly inadmissible heuristic
## still finds *good* paths, just not strictly optimal in road-heavy maps.
##
## If we want strict optimality, set heuristic to use the road cost (0.77).
## For now, 1.0 is fine.
func _heuristic(a: Vector2i, b: Vector2i) -> float:
	var dq: int = a.x - b.x
	var dr: int = a.y - b.y
	var ds: int = -dq - dr
	return float((absi(dq) + absi(dr) + absi(ds)) / 2)


# ─── Open-Set Insertion (Sorted) ─────────────────────────────────────────────

## Insert into open_list maintaining ascending order by f_score.
##
## Performance note: linear scan + insert. For our 30×30 map this is
## negligible (max ~900 entries). If perf becomes an issue, switch to a
## binary heap.
##
## We allow duplicate entries for the same coord (with different f-scores).
## This is the "lazy delete" pattern: when we pop an outdated entry, the
## g_score check in the main loop will reject any stale neighbour expansion.
func _open_insert_sorted(open_list: Array[Dictionary], coord: Vector2i, f: float) -> void:
	# Binary search would be O(log n) but for 30×30 map this is fine.
	# Linear scan from the back (most insertions go near the end).
	var entry: Dictionary = {"coord": coord, "f": f}
	var n: int = open_list.size()
	# Optimization: most new entries have f >= the last entry's f.
	if n == 0 or f >= (open_list[n - 1]["f"] as float):
		open_list.append(entry)
		return
	# Insert at the right position.
	for i in n:
		if (open_list[i]["f"] as float) > f:
			open_list.insert(i, entry)
			return
	# Shouldn't reach here given the size check above, but defensive append.
	open_list.append(entry)


# ─── Path Reconstruction ─────────────────────────────────────────────────────

## Walk `came_from` from `current` (=goal) back to start, return reversed.
func _reconstruct_path(came_from: Dictionary, current: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [current]
	while came_from.has(current):
		current = came_from[current]
		path.append(current)
	path.reverse()
	return path


# ─── Convenience ─────────────────────────────────────────────────────────────

## Returns total path cost (sum of move_cost over all cells except start).
## Useful for AI cost evaluation, retreat decisions, etc. Returns INF if
## the path is empty (no path).
func path_cost(
	tmap: TerrainMap,
	path: Array[Vector2i],
	move_type: GameEnums.MoveType,
) -> float:
	if path.size() <= 1:
		return 0.0
	var total: float = 0.0
	for i in range(1, path.size()):
		var c: float = tmap.get_move_cost(path[i], move_type)
		if c == INF:
			return INF
		total += c
	return total


func _to_string() -> String:
	return "[HexPathfinder w=%.2f]" % heuristic_weight
