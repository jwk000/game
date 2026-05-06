extends GutTest
##
## Unit tests for SplashResolver (T101.5).
## Verifies AoE damage resolution: friendly fire avoidance, radius gating,
## dead/invalid unit skipping, and damage application via take_damage.

const FakeUnitScript: GDScript = preload("res://tests/unit/helpers/fake_unit.gd")


# ─── Helpers ─────────────────────────────────────────────────────────────────

func _make_attacker_data() -> UnitData:
	# Catapult-like profile: 100 base damage, splash, deterministic.
	return FakeUnitScript.make_data(200, 100, 3, 1, 0, 8, 1.5)  # SIEGE attack


func _spawn_unit(faction: int, pos: Vector2, hp: int = 100,
		armor_t: int = 0, armor_v: int = 0) -> Node2D:
	var u: Node2D = FakeUnitScript.new()
	u.faction = faction
	u.data = FakeUnitScript.make_data(hp, 10, 0, armor_t, armor_v, 1, 0.0)
	u.global_position = pos
	add_child_autofree(u)
	return u


# ─── tiles_to_px ─────────────────────────────────────────────────────────────

func test_tiles_to_px_converts_correctly() -> void:
	# v0.0.5: TILE_SIZE_PX now follows HexGrid.DEFAULT_TILE_SIZE (80, was 32).
	# Test asserts the conversion contract, not a specific magic number.
	var ts: float = HexGrid.DEFAULT_TILE_SIZE
	assert_eq(SplashResolver.tiles_to_px(1.0), ts)
	assert_eq(SplashResolver.tiles_to_px(1.5), ts * 1.5)
	assert_eq(SplashResolver.tiles_to_px(0.0), 0.0)


# ─── resolve(): early returns ────────────────────────────────────────────────

func test_resolve_returns_empty_when_attacker_data_null() -> void:
	var hits: Array = SplashResolver.resolve(Vector2.ZERO, 64.0, 2, null, [])
	assert_eq(hits.size(), 0)


func test_resolve_returns_empty_when_radius_zero() -> void:
	var data := _make_attacker_data()
	var hits: Array = SplashResolver.resolve(Vector2.ZERO, 0.0, 2, data, [])
	assert_eq(hits.size(), 0)


func test_resolve_returns_empty_for_empty_candidate_list() -> void:
	var data := _make_attacker_data()
	var hits: Array = SplashResolver.resolve(Vector2.ZERO, 64.0, 2, data, [])
	assert_eq(hits.size(), 0)


# ─── resolve(): damage application ───────────────────────────────────────────

func test_resolve_damages_enemy_in_radius() -> void:
	var data := _make_attacker_data()
	var enemy: Node2D = _spawn_unit(1, Vector2(20, 0))  # FRIENDLY (vs attacker ENEMY=2)
	var hits: Array = SplashResolver.resolve(
		Vector2.ZERO, 64.0, 2, data, [enemy]
	)
	assert_eq(hits.size(), 1, "one enemy in radius hit")
	assert_eq(hits[0][0], enemy)
	assert_gt(hits[0][1], 0, "damage > 0")
	assert_eq(enemy.damage_log.size(), 1, "take_damage called once")


func test_resolve_skips_friendly_units() -> void:
	var data := _make_attacker_data()
	var ally: Node2D = _spawn_unit(2, Vector2(20, 0))  # SAME faction as attacker
	var hits: Array = SplashResolver.resolve(
		Vector2.ZERO, 64.0, 2, data, [ally]
	)
	assert_eq(hits.size(), 0, "ally NOT damaged (no friendly fire)")
	assert_eq(ally.damage_log.size(), 0)


func test_resolve_skips_units_outside_radius() -> void:
	var data := _make_attacker_data()
	# 100px away, radius 64 → outside
	var enemy: Node2D = _spawn_unit(1, Vector2(100, 0))
	var hits: Array = SplashResolver.resolve(
		Vector2.ZERO, 64.0, 2, data, [enemy]
	)
	assert_eq(hits.size(), 0)


func test_resolve_includes_units_at_exact_radius_edge() -> void:
	var data := _make_attacker_data()
	# Exactly at radius — should be hit (length_squared == radius_sq).
	var enemy: Node2D = _spawn_unit(1, Vector2(64, 0))
	var hits: Array = SplashResolver.resolve(
		Vector2.ZERO, 64.0, 2, data, [enemy]
	)
	assert_eq(hits.size(), 1, "edge hit included (<=)")


func test_resolve_skips_dead_units() -> void:
	var data := _make_attacker_data()
	var corpse: Node2D = _spawn_unit(1, Vector2(20, 0))
	corpse.kill()
	var hits: Array = SplashResolver.resolve(
		Vector2.ZERO, 64.0, 2, data, [corpse]
	)
	assert_eq(hits.size(), 0)


func test_resolve_skips_null_and_invalid_entries() -> void:
	var data := _make_attacker_data()
	var enemy: Node2D = _spawn_unit(1, Vector2(20, 0))
	var hits: Array = SplashResolver.resolve(
		Vector2.ZERO, 64.0, 2, data, [null, enemy]
	)
	assert_eq(hits.size(), 1, "null entries skipped, real enemy hit")


func test_resolve_damages_multiple_enemies() -> void:
	var data := _make_attacker_data()
	var e1: Node2D = _spawn_unit(1, Vector2(0, 10))
	var e2: Node2D = _spawn_unit(1, Vector2(0, -10))
	var e3: Node2D = _spawn_unit(1, Vector2(50, 0))  # within 64
	var e4: Node2D = _spawn_unit(1, Vector2(0, 200))  # outside
	var hits: Array = SplashResolver.resolve(
		Vector2.ZERO, 64.0, 2, data, [e1, e2, e3, e4]
	)
	assert_eq(hits.size(), 3, "3 in radius, 1 outside")


func test_resolve_distinguishes_factions() -> void:
	var data := _make_attacker_data()
	var ally: Node2D = _spawn_unit(2, Vector2(10, 0))
	var enemy: Node2D = _spawn_unit(1, Vector2(20, 0))
	var neutral: Node2D = _spawn_unit(0, Vector2(30, 0))  # 0 != 2 → counts as enemy
	var hits: Array = SplashResolver.resolve(
		Vector2.ZERO, 64.0, 2, data, [ally, enemy, neutral]
	)
	# ally skipped, both non-faction-2 hit
	assert_eq(hits.size(), 2)
	assert_eq(ally.damage_log.size(), 0)
	assert_eq(enemy.damage_log.size(), 1)
	assert_eq(neutral.damage_log.size(), 1)
