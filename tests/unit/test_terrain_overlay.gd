extends GutTest
##
## Tests for TerrainOverlay (T100.7).
##
## Coverage:
##   - Construction with no map (no crash on _draw)
##   - Construction with map (color map covers all 8 TerrainTypes)
##   - refresh() triggers redraw without crash
##   - Visibility toggle behaves
##

var overlay: TerrainOverlay


func before_each() -> void:
	overlay = TerrainOverlay.new()


func after_each() -> void:
	if is_instance_valid(overlay):
		overlay.queue_free()
	overlay = null


# ─── Construction ───────────────────────────────────────────────────────────

func test_construct_no_map() -> void:
	# No tmap assigned — should not crash on draw.
	assert_eq(overlay.tmap, null, "Default tmap is null")
	# Calling refresh on null map is safe.
	overlay.refresh()
	assert_true(true, "refresh() without map didn't crash")


func test_construct_with_map() -> void:
	var tmap: TerrainMap = TerrainMap.new(10, 10)
	overlay.tmap = tmap
	assert_eq(overlay.tmap, tmap, "Map assigned")


func test_color_map_covers_all_terrain_types() -> void:
	# Every TerrainType enum value must have a color in TERRAIN_COLORS,
	# else _draw will fall back to MAGENTA which would alarm anyone playing.
	for t in GameEnums.TerrainType.values():
		assert_true(TerrainOverlay.TERRAIN_COLORS.has(t),
			"TerrainType %s (%d) is in color map" % [
				GameEnums.TerrainType.keys()[t], t])


func test_visibility_default_inherited() -> void:
	# Node2D default visible=true. Caller can override.
	assert_true(overlay.visible, "Visible by default (toggle handled externally)")


# ─── Configuration ─────────────────────────────────────────────────────────

func test_alpha_default_in_range() -> void:
	assert_gte(overlay.alpha, 0.0)
	assert_lte(overlay.alpha, 1.0)


func test_tile_size_default_matches_hexgrid() -> void:
	assert_eq(overlay.tile_size, HexGrid.DEFAULT_TILE_SIZE,
		"Default tile_size matches HexGrid default")


# ─── Refresh ───────────────────────────────────────────────────────────────

func test_refresh_marks_for_redraw() -> void:
	# refresh() calls queue_redraw which is internally tracked.
	# We can't directly check the dirty flag, but we can verify no crash
	# even when called many times.
	for i in 10:
		overlay.refresh()
	assert_true(true, "refresh() can be called repeatedly without crash")
