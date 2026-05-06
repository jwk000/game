extends GutTest
##
## Unit tests for Projectile (T101.5).
## Verifies travel, hit detection, target tracking, and timeout-expiry behavior.
##
## Strategy: drive the projectile by calling _physics_process() directly with
## a fixed delta — no real physics step needed.

const FakeUnitScript: GDScript = preload("res://tests/unit/helpers/fake_unit.gd")
const ProjectileScript: GDScript = preload("res://scripts/battle/combat/projectile.gd")


# ─── Helpers ─────────────────────────────────────────────────────────────────

func _make_projectile(start_pos: Vector2, target_node: Node2D, target_pos: Vector2,
		speed: float = 800.0) -> Node2D:
	var p: Node2D = ProjectileScript.new()
	p.global_position = start_pos
	add_child_autofree(p)
	var payload := ProjectilePayload.new(null, FakeUnitScript.make_data(), 25, 0, 0.0, 1)
	p.setup(payload, target_node, target_pos, speed)
	return p


func _spawn_target(faction: int, pos: Vector2) -> Node2D:
	var u: Node2D = FakeUnitScript.new()
	u.faction = faction
	u.data = FakeUnitScript.make_data()
	u.global_position = pos
	add_child_autofree(u)
	return u


# ─── Setup ───────────────────────────────────────────────────────────────────

func test_setup_stores_payload_and_target() -> void:
	var target: Node2D = _spawn_target(2, Vector2(100, 0))
	var p: Node2D = _make_projectile(Vector2.ZERO, target, Vector2(100, 0), 500.0)
	assert_not_null(p.payload)
	assert_eq(p.payload.damage, 25)


func test_setup_clamps_speed_to_minimum() -> void:
	# Speed must be >= 1.0 to prevent stuck projectiles.
	var p: Node2D = _make_projectile(Vector2.ZERO, null, Vector2(100, 0), 0.0)
	# Drive one frame — should advance at least 1 px since speed clamped to 1.
	p._physics_process(1.0)
	assert_gt(p.global_position.length(), 0.0, "moved despite zero speed input")


# ─── Travel ──────────────────────────────────────────────────────────────────

func test_projectile_travels_toward_static_target() -> void:
	var p: Node2D = _make_projectile(Vector2.ZERO, null, Vector2(800, 0), 800.0)
	# 0.5s at 800 px/s = 400px; should be approximately at (400, 0).
	p._physics_process(0.5)
	assert_almost_eq(p.global_position.x, 400.0, 1.0)
	assert_almost_eq(p.global_position.y, 0.0, 0.001)


func test_projectile_rotates_to_face_movement() -> void:
	var p: Node2D = _make_projectile(Vector2.ZERO, null, Vector2(100, 100), 800.0)
	p._physics_process(0.05)
	# atan2(100, 100) = PI/4
	assert_almost_eq(p.rotation, PI * 0.25, 0.01)


# ─── Hit Detection ───────────────────────────────────────────────────────────

func test_projectile_emits_hit_signal_when_close() -> void:
	var p: Node2D = _make_projectile(Vector2.ZERO, null, Vector2(10, 0), 800.0)
	watch_signals(p)
	# 10px away, threshold is 8px. After enough travel projectile should fire hit.
	p._physics_process(0.05)  # 40px step but step >= dist will snap
	assert_signal_emitted(p, "projectile_hit")


func test_projectile_frees_itself_after_hit() -> void:
	var p: Node2D = _make_projectile(Vector2.ZERO, null, Vector2(5, 0), 800.0)
	# 5px away, threshold 8px → instant hit on first frame
	p._physics_process(0.016)
	# queue_free is deferred — wait one frame for it to take effect.
	await wait_frames(1)
	assert_false(is_instance_valid(p), "projectile freed after hit")


# ─── Target Tracking ─────────────────────────────────────────────────────────

func test_projectile_tracks_moving_alive_target() -> void:
	var target: Node2D = _spawn_target(2, Vector2(800, 0))
	var p: Node2D = _make_projectile(Vector2.ZERO, target, Vector2(800, 0), 800.0)
	# Move target while projectile is in flight.
	p._physics_process(0.1)  # moved 80px toward (800, 0)
	target.global_position = Vector2(800, 400)  # target jumps
	p._physics_process(0.1)  # next aim should now be toward (800, 400)
	# After re-aim the projectile should now have a Y component.
	assert_gt(p.global_position.y, 0.0, "projectile re-aimed at moved target")


func test_projectile_falls_back_to_last_pos_when_target_dies() -> void:
	var target: Node2D = _spawn_target(2, Vector2(800, 0))
	var p: Node2D = _make_projectile(Vector2.ZERO, target, Vector2(800, 0), 800.0)
	target.kill()
	# With dead target, _resolve_aim_position should return _target_pos = (800, 0).
	p._physics_process(0.5)  # 400px toward (800, 0)
	assert_almost_eq(p.global_position.x, 400.0, 1.0)
	assert_almost_eq(p.global_position.y, 0.0, 0.001)


# ─── Damage Resolution (regression: lifetime-safe self-resolve) ──────────────

func test_projectile_applies_damage_to_target_on_hit() -> void:
	# Regression: previously AttackResolver.connect(_on_ranged_hit) was used,
	# but resolver was a local RefCounted that GC'd before the projectile landed,
	# causing the callback to silently fail. Projectile now self-resolves damage.
	var target: Node2D = _spawn_target(2, Vector2(5, 0))
	var p: Node2D = _make_projectile(Vector2.ZERO, target, Vector2(5, 0), 800.0)
	# Tick once — distance 5px < HIT_THRESHOLD (8px) → instant hit
	p._physics_process(0.016)
	# Projectile self-resolves single-target damage to _target_unit.
	assert_eq(target.damage_log.size(), 1, "target took damage on projectile hit")
	assert_eq(target.damage_log[0][0], 25, "damage matches payload (25)")


func test_projectile_does_not_damage_dead_target_on_hit() -> void:
	var target: Node2D = _spawn_target(2, Vector2(5, 0))
	var p: Node2D = _make_projectile(Vector2.ZERO, target, Vector2(5, 0), 800.0)
	target.kill()
	p._physics_process(0.016)
	assert_eq(target.damage_log.size(), 0, "dead target not damaged")


# ─── Lifetime / Expiry ───────────────────────────────────────────────────────

func test_projectile_expires_after_max_lifetime() -> void:
	# Aim at a faraway target so distance never closes within MAX_LIFETIME at
	# slow speed.
	var p: Node2D = _make_projectile(Vector2.ZERO, null, Vector2(100000, 0), 1.0)
	watch_signals(p)
	p._physics_process(5.0)  # exactly MAX_LIFETIME_SEC
	assert_signal_emitted(p, "projectile_expired")
	await wait_frames(1)
	assert_false(is_instance_valid(p), "projectile freed after expiry")
