extends GutTest
##
## Unit tests for AttackResolver (T101.5).
## Verifies the dispatcher routing logic between MELEE / RANGED / SPLASH and
## confirms damage is applied / projectiles are spawned correctly.
##
## Headless mode (host=null) is tested too — used by tests that run without
## a SceneTree host.

const FakeUnitScript: GDScript = preload("res://tests/unit/helpers/fake_unit.gd")


# ─── Helpers ─────────────────────────────────────────────────────────────────

func _make_attacker(faction: int, atk_range: int, splash: float = 0.0,
		base_dmg: int = 20) -> Node2D:
	var u: Node2D = FakeUnitScript.new()
	u.faction = faction
	u.data = FakeUnitScript.make_data(100, base_dmg, 0, 0, 0, atk_range, splash)
	u.data.damage_variance = 0.0  # determinism
	add_child_autofree(u)
	return u


func _make_target(faction: int, pos: Vector2, hp: int = 100) -> Node2D:
	var u: Node2D = FakeUnitScript.new()
	u.faction = faction
	u.data = FakeUnitScript.make_data(hp, 5, 0, 0, 0, 1, 0.0)
	u.data.damage_variance = 0.0
	u.global_position = pos
	add_child_autofree(u)
	return u


func _make_host() -> Node2D:
	var host: Node2D = Node2D.new()
	add_child_autofree(host)
	return host


# ─── Classification helpers ──────────────────────────────────────────────────

func test_is_melee_true_when_range_is_one() -> void:
	var resolver := AttackResolver.new(null)
	var data: UnitData = FakeUnitScript.make_data(100, 10, 0, 0, 0, 1, 0.0)
	assert_true(resolver.is_melee(data))


func test_is_melee_false_for_ranged_unit() -> void:
	var resolver := AttackResolver.new(null)
	var data: UnitData = FakeUnitScript.make_data(100, 10, 0, 0, 0, 6, 0.0)
	assert_false(resolver.is_melee(data))


func test_is_splash_true_when_radius_positive() -> void:
	var resolver := AttackResolver.new(null)
	var data: UnitData = FakeUnitScript.make_data(100, 10, 0, 0, 0, 8, 1.5)
	assert_true(resolver.is_splash(data))


func test_is_splash_false_when_radius_zero() -> void:
	var resolver := AttackResolver.new(null)
	var data: UnitData = FakeUnitScript.make_data(100, 10, 0, 0, 0, 8, 0.0)
	assert_false(resolver.is_splash(data))


# ─── Noop / safety ───────────────────────────────────────────────────────────

func test_execute_attack_noop_when_attacker_null() -> void:
	var resolver := AttackResolver.new(null)
	var target: Node2D = _make_target(1, Vector2.ZERO)
	var result: Dictionary = resolver.execute_attack(null, target)
	assert_eq(result.get("kind"), "noop")


func test_execute_attack_noop_when_target_null() -> void:
	var resolver := AttackResolver.new(null)
	var attacker: Node2D = _make_attacker(2, 1)
	var result: Dictionary = resolver.execute_attack(attacker, null)
	assert_eq(result.get("kind"), "noop")


func test_execute_attack_noop_when_attacker_has_no_data() -> void:
	var resolver := AttackResolver.new(null)
	var attacker: Node2D = FakeUnitScript.new()
	attacker.faction = 2
	attacker.data = null
	add_child_autofree(attacker)
	var target: Node2D = _make_target(1, Vector2.ZERO)
	var result: Dictionary = resolver.execute_attack(attacker, target)
	assert_eq(result.get("kind"), "noop")


# ─── Melee path (instant damage) ─────────────────────────────────────────────

func test_melee_attack_applies_instant_damage() -> void:
	var host: Node2D = _make_host()
	var resolver := AttackResolver.new(host)
	var attacker: Node2D = _make_attacker(2, 1)
	var target: Node2D = _make_target(1, Vector2(20, 0))
	attacker.global_position = Vector2.ZERO

	var result: Dictionary = resolver.execute_attack(attacker, target)

	assert_eq(result.get("kind"), "melee")
	assert_gt(result.get("damage"), 0)
	assert_eq(target.damage_log.size(), 1, "target damaged exactly once")


func test_melee_works_without_host_no_swing_visual() -> void:
	# Headless mode — damage applies but no swing node spawned.
	var resolver := AttackResolver.new(null)
	var attacker: Node2D = _make_attacker(2, 1)
	var target: Node2D = _make_target(1, Vector2(20, 0))
	var result: Dictionary = resolver.execute_attack(attacker, target)
	assert_eq(result.get("kind"), "melee")
	assert_eq(target.damage_log.size(), 1)


func test_melee_spawns_swing_node_under_host() -> void:
	var host: Node2D = _make_host()
	var resolver := AttackResolver.new(host)
	var attacker: Node2D = _make_attacker(2, 1)
	var target: Node2D = _make_target(1, Vector2(40, 0))
	resolver.execute_attack(attacker, target)
	# host should have one MeleeSwing child added.
	var found_swing: bool = false
	for child in host.get_children():
		if child.get_script() != null and child.get_script().resource_path.ends_with("melee_swing.gd"):
			found_swing = true
			break
	assert_true(found_swing, "MeleeSwing node spawned under host")


# ─── Ranged path (projectile spawned, damage deferred) ───────────────────────

func test_ranged_attack_does_not_apply_damage_immediately() -> void:
	var host: Node2D = _make_host()
	var resolver := AttackResolver.new(host)
	var attacker: Node2D = _make_attacker(2, 6)
	var target: Node2D = _make_target(1, Vector2(192, 0))  # 6 tiles
	var result: Dictionary = resolver.execute_attack(attacker, target)

	assert_eq(result.get("kind"), "ranged")
	assert_not_null(result.get("projectile"), "projectile node spawned")
	assert_eq(target.damage_log.size(), 0, "damage NOT applied yet (projectile in flight)")


func test_ranged_headless_applies_instant_damage() -> void:
	# No host → no projectile possible → fallback is instant hit.
	var resolver := AttackResolver.new(null)
	var attacker: Node2D = _make_attacker(2, 6)
	var target: Node2D = _make_target(1, Vector2(192, 0))
	var result: Dictionary = resolver.execute_attack(attacker, target)

	assert_eq(result.get("kind"), "ranged")
	assert_null(result.get("projectile"))
	assert_eq(target.damage_log.size(), 1, "fallback damage in headless")


# ─── Splash path (projectile + AoE on hit) ───────────────────────────────────

func test_splash_attack_spawns_projectile_with_splash_payload() -> void:
	var host: Node2D = _make_host()
	var resolver := AttackResolver.new(host)
	var attacker: Node2D = _make_attacker(2, 8, 1.5, 100)
	var target: Node2D = _make_target(1, Vector2(256, 0))
	var result: Dictionary = resolver.execute_attack(attacker, target)

	assert_eq(result.get("kind"), "splash")
	var proj: Object = result.get("projectile")
	assert_not_null(proj, "splash projectile spawned")
	# Verify payload carries splash radius.
	assert_eq(proj.payload.splash_radius, 1.5)
	# No instant damage — splash resolves on hit.
	assert_eq(target.damage_log.size(), 0)


func test_splash_headless_resolves_immediately_at_target() -> void:
	# Headless: AttackResolver should resolve splash immediately at target pos.
	# Need at least one candidate unit reachable via host's _units, but host=null
	# here means _gather_unit_candidates returns []. So damage_log stays 0.
	# This test just verifies we don't crash + return correct kind.
	var resolver := AttackResolver.new(null)
	var attacker: Node2D = _make_attacker(2, 8, 1.5, 100)
	var target: Node2D = _make_target(1, Vector2(256, 0))
	var result: Dictionary = resolver.execute_attack(attacker, target)
	assert_eq(result.get("kind"), "splash")
	assert_null(result.get("projectile"), "no projectile in headless")
