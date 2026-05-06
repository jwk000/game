extends GutTest
##
## Unit tests for AbilityInstance — runtime instance of an ability.
## Covers cooldown, MP cost, target validation, range check, signal emission.
##
## Reference: scripts/abilities/ability_instance.gd
##

const FakeUnitScript := preload("res://tests/unit/helpers/fake_unit.gd")
const FakeAbilityScript := preload("res://tests/unit/helpers/fake_ability.gd")


# ─── Setup helpers ───────────────────────────────────────────────────────────

func _make_caster(p_faction: int = 1, p_max_mp: int = 100, p_pos: Vector2 = Vector2.ZERO) -> Node2D:
	var u: Node = FakeUnitScript.new()
	u.faction = p_faction
	u.data = FakeUnitScript.make_data()
	u.data.max_mp = p_max_mp
	u.current_mp = p_max_mp
	add_child_autofree(u)
	(u as Node2D).global_position = p_pos
	return u


func _make_target(p_faction: int = 2, p_pos: Vector2 = Vector2.ZERO) -> Node2D:
	var u: Node = FakeUnitScript.new()
	u.faction = p_faction
	u.data = FakeUnitScript.make_data()
	add_child_autofree(u)
	(u as Node2D).global_position = p_pos
	return u


# ─── Tests: construction & defaults ──────────────────────────────────────────

func test_default_state() -> void:
	var inst := AbilityInstance.new()
	assert_null(inst.data, "data null by default")
	assert_null(inst.caster, "caster null by default")
	assert_eq(inst.cooldown_remaining, 0.0, "cooldown 0 by default")
	assert_eq(inst.current_level, 1, "level 1 by default")
	assert_false(inst.is_ready(), "not ready when data is null")


func test_constructor_binds_data_and_caster() -> void:
	var caster := _make_caster()
	var data: AbilityData = FakeAbilityScript.make_ability("zap", 0, 5.0)
	var inst := AbilityInstance.new(data, caster, 1)
	assert_eq(inst.data.ability_id, &"zap")
	assert_eq(inst.caster, caster)
	assert_true(inst.is_ready(), "should be ready: no cooldown, alive caster, has data")


# ─── Tests: cooldown lifecycle ───────────────────────────────────────────────

func test_start_cooldown_sets_full_duration() -> void:
	var caster := _make_caster()
	var data: AbilityData = FakeAbilityScript.make_ability("cd_test", 0, 7.5)
	var inst := AbilityInstance.new(data, caster, 1)

	inst.start_cooldown()
	assert_eq(inst.cooldown_remaining, 7.5, "cooldown set to data.cooldown_sec[0]")
	assert_false(inst.is_ready(), "not ready while on cooldown")


func test_tick_decrements_cooldown_and_clamps_at_zero() -> void:
	var caster := _make_caster()
	var data: AbilityData = FakeAbilityScript.make_ability("cd_test", 0, 5.0)
	var inst := AbilityInstance.new(data, caster, 1)

	inst.start_cooldown()
	inst.tick(2.0)
	assert_eq(inst.cooldown_remaining, 3.0, "cooldown 5 - 2 = 3")
	inst.tick(10.0)
	assert_eq(inst.cooldown_remaining, 0.0, "tick clamps at 0 (not negative)")
	assert_true(inst.is_ready(), "ready after cooldown elapses")


func test_get_cooldown_fraction_progress() -> void:
	var caster := _make_caster()
	var data: AbilityData = FakeAbilityScript.make_ability("cd_test", 0, 10.0)
	var inst := AbilityInstance.new(data, caster, 1)

	# Ready (no cooldown): fraction = 1.0
	assert_eq(inst.get_cooldown_fraction(), 1.0)

	# Just cast: fraction = 0.0
	inst.start_cooldown()
	assert_eq(inst.get_cooldown_fraction(), 0.0)

	# Half-way: fraction = 0.5
	inst.tick(5.0)
	assert_eq(inst.get_cooldown_fraction(), 0.5)


# ─── Tests: try_cast — failure paths ─────────────────────────────────────────

func test_try_cast_fails_when_data_null() -> void:
	var inst := AbilityInstance.new()  # no data
	var result := inst.try_cast()
	assert_eq(result, AbilityInstance.CastResult.FAILED_NULL_DATA)


func test_try_cast_fails_when_passive() -> void:
	var caster := _make_caster()
	var data: AbilityData = FakeAbilityScript.make_ability("aura", 0, 0.0, 0, 6, true)  # is_passive=true
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast()
	assert_eq(result, AbilityInstance.CastResult.FAILED_PASSIVE_NOT_CASTABLE)


func test_try_cast_fails_on_cooldown() -> void:
	var caster := _make_caster()
	var data: AbilityData = FakeAbilityScript.make_ability("cd", 0, 10.0)
	var inst := AbilityInstance.new(data, caster, 1)
	inst.start_cooldown()

	var result := inst.try_cast()
	assert_eq(result, AbilityInstance.CastResult.FAILED_ON_COOLDOWN)


func test_try_cast_fails_when_no_mp() -> void:
	var caster := _make_caster(1, 50)  # max_mp 50
	caster.current_mp = 30  # not enough for 100-cost ability
	var data: AbilityData = FakeAbilityScript.make_ability("expensive", 100, 5.0)
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast()
	assert_eq(result, AbilityInstance.CastResult.FAILED_NO_MP)
	# MP must NOT be deducted on failure
	assert_eq(caster.current_mp, 30, "MP unchanged on failed cast")


func test_try_cast_fails_when_caster_dead() -> void:
	var caster: Node = _make_caster()
	caster.kill()  # _alive = false
	var data: AbilityData = FakeAbilityScript.make_ability("zap", 0, 5.0)
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast()
	assert_eq(result, AbilityInstance.CastResult.FAILED_CASTER_DEAD)


# ─── Tests: try_cast — success path ──────────────────────────────────────────

func test_try_cast_success_no_target() -> void:
	var caster := _make_caster(1, 100)
	var data: AbilityData = FakeAbilityScript.make_ability("aoe_around_self", 30, 5.0, 0, 6)  # NO_TARGET
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast()
	assert_eq(result, AbilityInstance.CastResult.SUCCESS)
	assert_eq(caster.current_mp, 70, "MP deducted: 100 - 30")
	assert_eq(inst.cooldown_remaining, 5.0, "cooldown started")


func test_try_cast_success_no_mp_cost() -> void:
	var caster := _make_caster(1, 0)  # no mana pool
	var data: AbilityData = FakeAbilityScript.make_ability("free", 0, 5.0, 0, 6)
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast()
	assert_eq(result, AbilityInstance.CastResult.SUCCESS)


# ─── Tests: try_cast — target validation ────────────────────────────────────

func test_try_cast_fails_invalid_target_when_required() -> void:
	var caster := _make_caster(1)
	var data: AbilityData = FakeAbilityScript.make_ability(
		"heal_ally", 0, 5.0, 0,
		GameEnums.TargetType.ALLY,
	)
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast(null)
	assert_eq(result, AbilityInstance.CastResult.FAILED_INVALID_TARGET)


func test_try_cast_succeeds_on_valid_ally() -> void:
	var caster := _make_caster(1)
	var ally := _make_target(1)  # same faction
	var data: AbilityData = FakeAbilityScript.make_ability(
		"heal_ally", 0, 5.0, 0,
		GameEnums.TargetType.ALLY,
	)
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast(ally)
	assert_eq(result, AbilityInstance.CastResult.SUCCESS)


func test_try_cast_fails_on_wrong_faction_for_ally_target() -> void:
	var caster := _make_caster(1)
	var enemy := _make_target(2)  # different faction
	var data: AbilityData = FakeAbilityScript.make_ability(
		"heal_ally", 0, 5.0, 0,
		GameEnums.TargetType.ALLY,
	)
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast(enemy)
	assert_eq(result, AbilityInstance.CastResult.FAILED_INVALID_TARGET)


func test_try_cast_fails_out_of_range() -> void:
	var caster: Node2D = _make_caster(1, 100, Vector2(0, 0))
	# Place enemy 320 px away → 10 tiles. cast_range=5 tiles → 160 px.
	var enemy: Node2D = _make_target(2, Vector2(320, 0))
	var data: AbilityData = FakeAbilityScript.make_ability(
		"shoot_enemy", 0, 5.0, 5,  # cast_range = 5 tiles = 160 px
		GameEnums.TargetType.ENEMY,
	)
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast(enemy)
	assert_eq(result, AbilityInstance.CastResult.FAILED_OUT_OF_RANGE)


func test_try_cast_succeeds_within_range() -> void:
	var caster: Node2D = _make_caster(1, 100, Vector2(0, 0))
	var enemy: Node2D = _make_target(2, Vector2(100, 0))  # 100 px = ~3 tiles
	var data: AbilityData = FakeAbilityScript.make_ability(
		"shoot_enemy", 0, 5.0, 5,  # cast_range = 5 tiles = 160 px
		GameEnums.TargetType.ENEMY,
	)
	var inst := AbilityInstance.new(data, caster, 1)

	var result := inst.try_cast(enemy)
	assert_eq(result, AbilityInstance.CastResult.SUCCESS)


# ─── Tests: cast effects ─────────────────────────────────────────────────────

func test_successful_cast_starts_cooldown() -> void:
	var caster := _make_caster(1, 100)
	var data: AbilityData = FakeAbilityScript.make_ability("test", 20, 8.0, 0, 6)
	var inst := AbilityInstance.new(data, caster, 1)

	inst.try_cast()
	assert_eq(inst.cooldown_remaining, 8.0)
	assert_false(inst.is_ready(), "not ready after cast")
