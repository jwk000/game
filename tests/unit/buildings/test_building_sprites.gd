extends GutTest
##
## T220 - Verifies all 9 M2 placeholder building sprites are on disk,
## importable by Godot, loadable as Texture2D, and meet the 64×64 contract.
##
## These are Tier-1 AI-generated placeholders that will be replaced in M5.
## The test only enforces:
##   - File exists at the canonical res:// path
##   - Loads as a non-null Texture2D (Godot import succeeded)
##   - Size is exactly 64×64 (T220 placeholder spec)
##
## Reference: docs/02-base-camp/dev-plan-m2.md §4 (T220)
##            docs/art-prompt-library.md §4 (building stage frame convention)


const SPRITE_PATHS: Array[String] = [
	"res://art/buildings/human/hq_human.png",
	"res://art/buildings/human/farm_human.png",
	"res://art/buildings/human/goldmine_human.png",
	"res://art/buildings/human/lumbermill_human.png",
	"res://art/buildings/human/barracks_human.png",
	"res://art/buildings/human/arcane_sanctum_human.png",
	"res://art/buildings/human/altar_human.png",
	"res://art/buildings/human/general_store_human.png",
	"res://art/buildings/human/research_lab_human.png",
]

const EXPECTED_SIZE: Vector2i = Vector2i(64, 64)


func test_all_9_placeholder_sprites_exist() -> void:
	assert_eq(SPRITE_PATHS.size(), 9,
		"M2 ships exactly 9 building sprites (per dev plan §4 T220)")
	for path in SPRITE_PATHS:
		assert_true(ResourceLoader.exists(path),
			"Missing placeholder sprite (run Godot --import?): %s" % path)


func test_all_sprites_load_as_texture2d() -> void:
	for path in SPRITE_PATHS:
		var tex: Texture2D = load(path) as Texture2D
		assert_not_null(tex, "Failed to load as Texture2D: %s" % path)


func test_all_sprites_are_64x64() -> void:
	for path in SPRITE_PATHS:
		var tex: Texture2D = load(path) as Texture2D
		if tex == null:
			continue  # Already failed in previous test; skip to avoid noise
		var size: Vector2i = tex.get_size()
		assert_eq(size, EXPECTED_SIZE,
			"%s must be 64×64 placeholder (got %s)" % [path, str(size)])


func test_each_building_id_has_matching_sprite() -> void:
	# Cross-check: every M2 .tres building_id has a matching art/buildings/human/{id}.png
	const TRES_PATHS: Array[String] = [
		"res://resources/buildings/human/hq_human.tres",
		"res://resources/buildings/human/farm_human.tres",
		"res://resources/buildings/human/goldmine_human.tres",
		"res://resources/buildings/human/lumbermill_human.tres",
		"res://resources/buildings/human/barracks_human.tres",
		"res://resources/buildings/human/arcane_sanctum_human.tres",
		"res://resources/buildings/human/altar_human.tres",
		"res://resources/buildings/human/general_store_human.tres",
		"res://resources/buildings/human/research_lab_human.tres",
	]
	for tres_path in TRES_PATHS:
		var bd: BuildingData = load(tres_path) as BuildingData
		assert_not_null(bd, "Failed to load tres: %s" % tres_path)
		if bd == null:
			continue
		var expected_sprite: String = "res://art/buildings/human/%s.png" % String(bd.building_id)
		assert_true(ResourceLoader.exists(expected_sprite),
			"BuildingData '%s' has no matching sprite at %s" % [bd.building_id, expected_sprite])
