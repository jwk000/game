@tool
extends Node2D
class_name TerrainOverlay
##
## TerrainOverlay - Debug visualization of a TerrainMap.
##
## Draws every cell of a TerrainMap as a colored hex polygon. Color encodes
## terrain type. Useful for verifying:
##   - Map dimensions and orientation match design
##   - Obstacle placement (mountains, water, buildings) is correct
##   - Units route around obstacles via the pathfinder
##
## Usage:
##   var overlay := TerrainOverlay.new()
##   overlay.tmap = my_terrain_map
##   overlay.tile_size = 32.0
##   overlay.position = world_origin  # (0,0) in axial = this world pos
##   parent.add_child(overlay)
##
## Performance: redraws only when needed (call queue_redraw() after changing
## terrain). Each draw iterates all cells; 30×30 = 900 small polygons is fine.
##
## Toggle visibility via .visible = false/true (no cost when hidden).

# ─── Configuration ───────────────────────────────────────────────────────────

## The terrain to visualize. If null, draws nothing.
var tmap: TerrainMap = null

## Tile size matching the HexGrid used for unit positioning.
## Defaults to HexGrid canonical so headless tests / inspector-loaded scenes
## without an explicit set use the right size.
@export var tile_size: float = HexGrid.DEFAULT_TILE_SIZE

## How transparent the overlay is. Lower = subtler debug overlay.
@export_range(0.0, 1.0, 0.05) var alpha: float = 0.35

## Whether to draw a thin outline on each hex (helps see grid lines).
@export var draw_outline: bool = true

## Outline color (multiplied by alpha).
@export var outline_color: Color = Color(0.0, 0.0, 0.0, 1.0)

## Outline thickness in pixels.
@export var outline_width: float = 1.0


# ─── Color Map (TerrainType → Color) ────────────────────────────────────────
# Designed to be readable at low alpha:
# - GRASS    : muted green
# - FOREST   : deeper green
# - HILL     : tan/brown
# - SWAMP    : dark olive
# - WATER    : blue
# - MOUNTAIN : gray (impassable)
# - ROAD     : warm tan
# - BUILDING : red (impassable, both ground + flying)

const TERRAIN_COLORS: Dictionary = {
	GameEnums.TerrainType.GRASS:    Color(0.45, 0.70, 0.30),
	GameEnums.TerrainType.FOREST:   Color(0.20, 0.50, 0.20),
	GameEnums.TerrainType.HILL:     Color(0.65, 0.50, 0.30),
	GameEnums.TerrainType.SWAMP:    Color(0.40, 0.45, 0.20),
	GameEnums.TerrainType.WATER:    Color(0.20, 0.45, 0.85),
	GameEnums.TerrainType.MOUNTAIN: Color(0.50, 0.50, 0.55),
	GameEnums.TerrainType.ROAD:     Color(0.75, 0.65, 0.45),
	GameEnums.TerrainType.BUILDING: Color(0.75, 0.25, 0.25),
}


# ─── Drawing ─────────────────────────────────────────────────────────────────

func _draw() -> void:
	if tmap == null:
		return

	# Pre-compute the 6 hex corner offsets (pointy-top).
	# Pointy-top corners are at angles 30°, 90°, 150°, 210°, 270°, 330°.
	var corners: PackedVector2Array = PackedVector2Array()
	for i in 6:
		var angle_deg: float = 60.0 * float(i) - 30.0  # -30, 30, 90, 150, 210, 270
		var angle_rad: float = deg_to_rad(angle_deg)
		corners.append(Vector2(cos(angle_rad), sin(angle_rad)) * tile_size)

	# Iterate cells. We always draw GRASS-default-only-explicit non-default cells
	# would skip too much; for debug we want EVERY cell visible so user sees
	# the grid. Loop over the full bounds.
	for q in tmap.width:
		for r in tmap.height:
			var coord: Vector2i = Vector2i(q, r)
			var center: Vector2 = HexGrid.axial_to_pixel_static(coord, tile_size)

			# Build absolute polygon for this cell.
			var poly: PackedVector2Array = PackedVector2Array()
			for c in corners:
				poly.append(center + c)

			# Fill color.
			var ttype: GameEnums.TerrainType = tmap.get_terrain(coord)
			var fill: Color = TERRAIN_COLORS.get(ttype, Color.MAGENTA) as Color
			fill.a = alpha
			draw_colored_polygon(poly, fill)

			# Outline.
			if draw_outline:
				var line_color: Color = outline_color
				line_color.a = alpha * 0.8
				# draw_polyline closes when we add the first point at the end.
				var outline: PackedVector2Array = poly.duplicate()
				outline.append(poly[0])
				draw_polyline(outline, line_color, outline_width, true)


# ─── External Trigger ────────────────────────────────────────────────────────

## Force a redraw. Call after modifying the underlying TerrainMap.
func refresh() -> void:
	queue_redraw()
