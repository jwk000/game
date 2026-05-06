extends GutTest
##
## Unit tests for ProjectilePayload (T101.5).
## Verifies the immutable carrier struct that travels with a projectile from
## launch to impact, snapshotting attack data so impact resolves correctly even
## if the attacker dies mid-flight.


func test_default_init_is_safe() -> void:
	var p := ProjectilePayload.new()
	assert_null(p.attacker, "default attacker is null")
	assert_null(p.attacker_data, "default attacker_data is null")
	assert_eq(p.damage, 0)
	assert_eq(p.attack_type, 0)
	assert_eq(p.splash_radius, 0.0)
	assert_eq(p.faction, 0)


func test_full_init_populates_fields() -> void:
	var node := Node.new()
	var data := UnitData.new()
	data.unit_id = &"test"
	var p := ProjectilePayload.new(node, data, 42, 2, 1.5, 1)
	assert_eq(p.attacker, node)
	assert_eq(p.attacker_data, data)
	assert_eq(p.damage, 42)
	assert_eq(p.attack_type, 2)
	assert_eq(p.splash_radius, 1.5)
	assert_eq(p.faction, 1)
	node.free()


func test_is_splash_false_when_radius_zero() -> void:
	var p := ProjectilePayload.new(null, null, 10, 0, 0.0, 0)
	assert_false(p.is_splash(), "splash_radius=0 means single target")


func test_is_splash_true_when_radius_positive() -> void:
	var p := ProjectilePayload.new(null, null, 10, 0, 1.5, 0)
	assert_true(p.is_splash(), "splash_radius>0 means AoE")


func test_is_splash_treats_negative_as_not_splash() -> void:
	# Defensive: negative radius is invalid input but should not crash.
	var p := ProjectilePayload.new(null, null, 10, 0, -1.0, 0)
	assert_false(p.is_splash())
