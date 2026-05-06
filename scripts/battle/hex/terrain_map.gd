@tool
extends RefCounted
class_name TerrainMap
##
## TerrainMap - 2D grid of TerrainType cells stored on a hex grid.
##
## Storage: Dictionary[Vector2i, TerrainType] (sparse).
##   - Sparse storage = only non-default cells are stored.
##   - Anything outside `bounds` is treated as MOUNTAIN (impassable).
##   - Default fill (within bounds) is GRASS.
##
## Bounds: rectangular in axial-coord space (q ∈ [0, width), r ∈ [0, height)).
##   The "rectangle" looks parallelogram-shaped on the hex layout, but it's
##   the simplest scheme. Per GDD §5.1: 30×30 standard.
##
## Reference:
##   - docs/05-field-map/README.md §5.1 (terrain spec)
##   - docs/09-technical (hex map approach)

# ─── Defaults ────────────────────────────────────────────────────────────────

## GDD §5.1 standard battlefield size.
const DEFAULT_WIDTH: int = 30
const DEFAULT_HEIGHT: int = 30


# ─── State ───────────────────────────────────────────────────────────────────

## Width / height in tiles.
var width: int = DEFAULT_WIDTH
var height: int = DEFAULT_HEIGHT

## Default terrain for cells we never explicitly set (saves memory for big maps).
var default_terrain: GameEnums.TerrainType = GameEnums.TerrainType.GRASS

## Sparse override: only stores cells != default_terrain.
## Key = Vector2i axial coord, Value = TerrainType.
var _cells: Dictionary = {}

## Optional shared HexGrid instance for coord conversion. Created on demand.
var hex_grid: HexGrid


# ─── Construction ────────────────────────────────────────────────────────────

func _init(
	w: int = DEFAULT_WIDTH,
	h: int = DEFAULT_HEIGHT,
	fill: GameEnums.TerrainType = GameEnums.TerrainType.GRASS,
	tile_size: float = HexGrid.DEFAULT_TILE_SIZE,
) -> void:
	# Defensive: nonsense bounds shouldn't crash. Caller will see push_error.
	if w <= 0 or h <= 0:
		push_error("TerrainMap requires positive dimensions, got %dx%d. Using defaults." % [w, h])
		width = DEFAULT_WIDTH
		height = DEFAULT_HEIGHT
	else:
		width = w
		height = h
	default_terrain = fill
	hex_grid = HexGrid.new(tile_size)


# ─── Bounds ──────────────────────────────────────────────────────────────────

## Is `coord` inside this map's bounds?
func is_in_bounds(coord: Vector2i) -> bool:
	return coord.x >= 0 and coord.x < width and coord.y >= 0 and coord.y < height


## Iterate every cell in bounds. Used for serialization, debug, full scans.
## Returns Array of Vector2i. Caller responsibility to not mutate during iteration.
func all_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.resize(width * height)
	var i: int = 0
	for q in width:
		for r in height:
			out[i] = Vector2i(q, r)
			i += 1
	return out


# ─── Get / Set ───────────────────────────────────────────────────────────────

## Get terrain at `coord`. Returns MOUNTAIN if out of bounds (impassable wall).
##
## This makes pathfinding correctly treat the map edge as a wall — out-of-bounds
## pixels are walls, not "open infinite plane".
func get_terrain(coord: Vector2i) -> GameEnums.TerrainType:
	if not is_in_bounds(coord):
		return GameEnums.TerrainType.MOUNTAIN
	if _cells.has(coord):
		return _cells[coord]
	return default_terrain


## Set terrain at `coord`. Out-of-bounds writes are silently ignored
## (defensive: caller might procedurally generate near edges).
##
## If `terrain` equals default_terrain, the entry is removed from _cells
## to keep storage sparse.
func set_terrain(coord: Vector2i, terrain: GameEnums.TerrainType) -> void:
	if not is_in_bounds(coord):
		return  # silent — see docstring
	if terrain == default_terrain:
		_cells.erase(coord)
	else:
		_cells[coord] = terrain


## Bulk fill a rectangle (axial-rect) with `terrain`.
## Useful for procedural setup: forests, lakes, etc.
##
## `q_start`/`r_start` inclusive; `q_end`/`r_end` exclusive.
func fill_rect(
	q_start: int, r_start: int,
	q_end: int, r_end: int,
	terrain: GameEnums.TerrainType,
) -> void:
	# Defensive: clamp to valid range so callers can pass loose coords.
	q_start = max(0, q_start)
	r_start = max(0, r_start)
	q_end = min(width, q_end)
	r_end = min(height, r_end)
	for q in range(q_start, q_end):
		for r in range(r_start, r_end):
			set_terrain(Vector2i(q, r), terrain)


# ─── Movement Queries ────────────────────────────────────────────────────────

## Speed multiplier at `coord` for a unit with `move_type`.
## Returns 0.0 for impassable (out-of-bounds, water/mountain for ground, etc.)
##
## This is the primary query for the pathfinder.
func get_speed_at(coord: Vector2i, move_type: GameEnums.MoveType) -> float:
	var t: GameEnums.TerrainType = get_terrain(coord)
	return GameEnums.get_terrain_speed(t, move_type)


## Is the cell walkable for `move_type`?
func is_walkable(coord: Vector2i, move_type: GameEnums.MoveType) -> bool:
	return get_speed_at(coord, move_type) > 0.0


## Movement cost to ENTER `coord` (used by A*).
## Cost = 1.0 / speed_multiplier. Higher cost = slower terrain = pathfinder
## prefers faster routes. Impassable returns INF.
##
## Example: entering a HILL (60% speed) costs 1/0.60 ≈ 1.67.
func get_move_cost(coord: Vector2i, move_type: GameEnums.MoveType) -> float:
	var speed: float = get_speed_at(coord, move_type)
	if speed <= 0.0:
		return INF
	return 1.0 / speed


# ─── Neighbour Queries (combine HexGrid + walkability) ───────────────────────

## Get walkable neighbours of `coord` for a unit with `move_type`.
## Filters out: out-of-bounds + impassable terrain.
##
## Hot path for pathfinder — keep allocations small.
func walkable_neighbours(coord: Vector2i, move_type: GameEnums.MoveType) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	# Direct iteration avoids HexGrid.neighbours() allocation overhead.
	for dir in HexGrid.NEIGHBOUR_DIRS:
		var n: Vector2i = coord + dir
		if not is_in_bounds(n):
			continue
		if not is_walkable(n, move_type):
			continue
		out.append(n)
	return out


# ─── Save/Load Hooks (for future serialization) ─────────────────────────────

## Export to plain Dict. Enables save/load, level-editor, JSON export.
## Format: { "width": w, "height": h, "default": int, "cells": { "q,r": int, ... } }
func to_dict() -> Dictionary:
	var cells_dict: Dictionary = {}
	for k in _cells.keys():
		var coord: Vector2i = k as Vector2i
		cells_dict["%d,%d" % [coord.x, coord.y]] = int(_cells[k])
	return {
		"width": width,
		"height": height,
		"default": int(default_terrain),
		"cells": cells_dict,
	}


## Import from plain Dict (inverse of to_dict).
## Returns Array[String] of error messages; empty = OK.
func from_dict(data: Dictionary) -> Array[String]:
	var errs: Array[String] = []
	if not data.has("width") or not data.has("height"):
		errs.append("Missing width/height in TerrainMap dict")
		return errs
	width = int(data["width"])
	height = int(data["height"])
	default_terrain = data.get("default", GameEnums.TerrainType.GRASS) as GameEnums.TerrainType
	_cells.clear()
	var src_cells: Dictionary = data.get("cells", {})
	for key in src_cells.keys():
		var parts: PackedStringArray = (key as String).split(",")
		if parts.size() != 2:
			errs.append("Bad cell key: %s" % key)
			continue
		var coord := Vector2i(int(parts[0]), int(parts[1]))
		_cells[coord] = src_cells[key] as GameEnums.TerrainType
	return errs


# ─── Debug ───────────────────────────────────────────────────────────────────

func _to_string() -> String:
	return "[TerrainMap %dx%d default=%s overrides=%d]" % [
		width, height,
		GameEnums.TerrainType.keys()[default_terrain],
		_cells.size(),
	]
