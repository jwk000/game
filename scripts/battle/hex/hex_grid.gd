@tool
extends RefCounted
class_name HexGrid
##
## HexGrid - Pointy-top axial-coordinate hex grid math.
##
## Reference: https://www.redblobgames.com/grids/hexagons/
##
## Coordinate System: AXIAL (q, r) — also stored as Vector2i.
##   - q is the "column" axis (east).
##   - r is the "row" axis (south-east in pointy-top).
##   - Implicit s = -q - r (cube coord, only used for distance).
##
## Orientation: POINTY-TOP (flat sides on left/right).
##   This matches our top-down 2D camera best (units march in horizontal lines).
##
## Pixel layout (pointy-top):
##   width  = sqrt(3) * size
##   height = 2 * size
##   x = size * sqrt(3) * (q + r/2)
##   y = size * 1.5 * r
##
## Grid bounds (per docs/05-field-map): 30×30 tiles, but this class is bound-
## agnostic. Bounds enforcement is the caller's job (TerrainMap).
##
## Performance: All ops are O(1) except `ring()` and `range()` which are O(n²).
## No allocations in hot paths beyond what's strictly necessary.

# ─── Constants ───────────────────────────────────────────────────────────────

## Tile "size" = distance from center to corner. Per GDD §5.1: 64px tiles
## means width=64 (corner-to-corner) for our pointy-top, so size = 32.
##
## Caller can override via `new_with_size()` for unit tests.
## Default hex tile "size" (= the radius from center to corner, NOT the
## flat-side width). With pointy-top math:
##   width  ≈ size * √3   ≈ size * 1.732
##   height = size * 2
## v0.0.5 bumped 32 → 80 so that one hex (~138px wide) fully contains a
## VISUAL_SCALE=3.5 unit body (~112px diameter) instead of being smaller
## than the unit on top of it.
const DEFAULT_TILE_SIZE: float = 80.0

## sqrt(3) cached for perf (Godot doesn't have a const for this).
const SQRT_3: float = 1.7320508075688772

## Six neighbour deltas in axial coords. Order is canonical:
##   0: E   (q+1, r  )
##   1: NE  (q+1, r-1)
##   2: NW  (q  , r-1)
##   3: W   (q-1, r  )
##   4: SW  (q-1, r+1)
##   5: SE  (q  , r+1)
const NEIGHBOUR_DIRS: Array[Vector2i] = [
	Vector2i( 1,  0),  # E
	Vector2i( 1, -1),  # NE
	Vector2i( 0, -1),  # NW
	Vector2i(-1,  0),  # W
	Vector2i(-1,  1),  # SW
	Vector2i( 0,  1),  # SE
]


# ─── Instance State ──────────────────────────────────────────────────────────

var tile_size: float = DEFAULT_TILE_SIZE


func _init(size: float = DEFAULT_TILE_SIZE) -> void:
	# Defensive: a zero/negative size makes pixel conversion produce garbage.
	if size <= 0.0:
		push_error("HexGrid tile_size must be > 0, got %f. Falling back to default." % size)
		tile_size = DEFAULT_TILE_SIZE
	else:
		tile_size = size


# ─── Coordinate Conversion ───────────────────────────────────────────────────

## Axial (q, r) → world-space pixel position (Vector2).
## Origin (0, 0) maps to pixel (0, 0). Caller can offset later.
func axial_to_pixel(coord: Vector2i) -> Vector2:
	return axial_to_pixel_static(coord, tile_size)


## World-space pixel → axial (q, r). Snaps to nearest hex.
##
## Algorithm: convert to fractional axial, then round-via-cube to nearest.
## The cube round is essential — naive rounding of (q, r) misclassifies
## tiles near hex edges.
func pixel_to_axial(pixel: Vector2) -> Vector2i:
	return pixel_to_axial_static(pixel, tile_size)


## Static variant of axial_to_pixel — caller supplies tile_size.
## Use when you don't have a HexGrid instance handy (e.g. MovementController).
static func axial_to_pixel_static(coord: Vector2i, size: float) -> Vector2:
	var q: float = float(coord.x)
	var r: float = float(coord.y)
	var x: float = size * SQRT_3 * (q + r * 0.5)
	var y: float = size * 1.5 * r
	return Vector2(x, y)


## Static variant of pixel_to_axial.
static func pixel_to_axial_static(pixel: Vector2, size: float) -> Vector2i:
	var q_frac: float = (pixel.x * SQRT_3 / 3.0 - pixel.y / 3.0) / size
	var r_frac: float = (pixel.y * 2.0 / 3.0) / size
	return _axial_round_static(q_frac, r_frac)


## Static cube-round helper for the two static converters above.
static func _axial_round_static(q_frac: float, r_frac: float) -> Vector2i:
	var s_frac: float = -q_frac - r_frac
	var q: int = int(round(q_frac))
	var r: int = int(round(r_frac))
	var s: int = int(round(s_frac))

	var dq: float = abs(float(q) - q_frac)
	var dr: float = abs(float(r) - r_frac)
	var ds: float = abs(float(s) - s_frac)

	if dq > dr and dq > ds:
		q = -r - s
	elif dr > ds:
		r = -q - s
	# else: s drift absorbed; we don't store s.
	return Vector2i(q, r)


## Round fractional axial to nearest valid integer axial via cube-round.
##
## See: https://www.redblobgames.com/grids/hexagons/#rounding
func _axial_round(q_frac: float, r_frac: float) -> Vector2i:
	var s_frac: float = -q_frac - r_frac
	var q: int = int(round(q_frac))
	var r: int = int(round(r_frac))
	var s: int = int(round(s_frac))

	var dq: float = abs(float(q) - q_frac)
	var dr: float = abs(float(r) - r_frac)
	var ds: float = abs(float(s) - s_frac)

	# Reset the largest diff to maintain q+r+s=0 invariant.
	if dq > dr and dq > ds:
		q = -r - s
	elif dr > ds:
		r = -q - s
	# else: s is fixed (we don't store it).
	return Vector2i(q, r)


# ─── Neighbours ──────────────────────────────────────────────────────────────

## Get the 6 neighbours of `coord` in canonical order (E, NE, NW, W, SW, SE).
## Result includes ALL neighbours regardless of map bounds — caller filters.
func neighbours(coord: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.resize(6)
	for i in 6:
		out[i] = coord + NEIGHBOUR_DIRS[i]
	return out


## Get the single neighbour in direction `dir_index` (0-5, see NEIGHBOUR_DIRS).
func neighbour(coord: Vector2i, dir_index: int) -> Vector2i:
	# Defensive: clamp out-of-range to valid index.
	var i: int = posmod(dir_index, 6)
	return coord + NEIGHBOUR_DIRS[i]


# ─── Distance ────────────────────────────────────────────────────────────────

## Hex distance between two axial coords. This is the # of hex steps along
## the shortest path (no obstacles). Always >= 0.
##
## Formula: (|dq| + |dr| + |dq+dr|) / 2  (the cube-distance derivation).
func distance(a: Vector2i, b: Vector2i) -> int:
	var dq: int = a.x - b.x
	var dr: int = a.y - b.y
	# +ds = -(dq+dr) but we want abs anyway.
	var ds: int = -dq - dr
	return (absi(dq) + absi(dr) + absi(ds)) / 2


# ─── Range / Ring ────────────────────────────────────────────────────────────

## All hexes within `radius` of `center`, INCLUSIVE of center.
## Returns 1 + 3*radius*(radius+1) hexes (e.g. radius=1 → 7, radius=2 → 19).
##
## Use case: ability AOE, sight range, splash damage.
func range_around(center: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if radius < 0:
		return out
	# Standard cube-coords range scan, projected to axial.
	for q in range(-radius, radius + 1):
		var r_min: int = max(-radius, -q - radius)
		var r_max: int = min(radius, -q + radius)
		for r in range(r_min, r_max + 1):
			out.append(center + Vector2i(q, r))
	return out


## Ring of hexes EXACTLY `radius` away. Empty for radius <= 0 (returns center
## for radius == 0 as a corner case for caller convenience).
##
## Use case: aura visualization, "ring of fire" abilities.
func ring(center: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if radius < 0:
		return out
	if radius == 0:
		out.append(center)
		return out
	# Walk: start radius steps in dir 4 (SW), then walk dir 0..5 each radius times.
	var hex: Vector2i = center + NEIGHBOUR_DIRS[4] * radius
	for side in 6:
		for _step in radius:
			out.append(hex)
			hex = hex + NEIGHBOUR_DIRS[side]
	return out


# ─── Linear Interpolation ────────────────────────────────────────────────────

## Linear interpolation between two hexes. Returns `steps + 1` hexes including
## both endpoints. Used for line-of-sight, projectile paths, ability targeting.
##
## Note: `steps` is typically `distance(a, b)`. Caller controls granularity.
func line(a: Vector2i, b: Vector2i, steps: int = -1) -> Array[Vector2i]:
	var n: int = steps if steps >= 0 else distance(a, b)
	var out: Array[Vector2i] = []
	if n <= 0:
		out.append(a)
		return out
	# Tiny epsilon to break ties consistently (always lerp through the same
	# tile when crossing exactly on a hex boundary).
	var aq: float = float(a.x) + 1e-6
	var ar: float = float(a.y) + 1e-6
	var bq: float = float(b.x) + 1e-6
	var br: float = float(b.y) + 1e-6
	for i in n + 1:
		var t: float = float(i) / float(n)
		var q: float = lerp(aq, bq, t)
		var r: float = lerp(ar, br, t)
		out.append(_axial_round(q, r))
	return out


# ─── Debug ───────────────────────────────────────────────────────────────────

func _to_string() -> String:
	return "[HexGrid tile_size=%.1f]" % tile_size
