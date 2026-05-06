extends GutTest
##
## Unit tests for UnitBase minimal auto-cast AI (v0.0.3, T112 demo wiring).
##
## Covers the policy implemented in scripts/units/unit_base.gd:
##   _auto_cast_abilities() / _pick_auto_cast_target() / _find_lowest_hp_ally()
##
## Behaviour under test:
##   - Active abilities cast when ready + valid target available
##   - Passives never trigger via auto-cast
##   - On-cooldown abilities are skipped
##   - ENEMY targets use current_target if alive + in cast range
##   - ALLY abilities pick lowest-HP friendly in cast range
##   - ALLY-only abilities exclude self; ALLY_INCLUDING_SELF includes self
##   - SELF / NO_TARGET abilities cast without a target lookup
##   - When multiple ready abilities exist, all that match cast same tick
##


# ─── Test helpers ────────────────────────────────────────────────────────────

const _GROUP_BATTLE_SCENE := "battle_scene"


## A minimal stand-in for BattleScene that satisfies UnitBase's context lookup:
## must be in group "battle_scene" and expose get_all_live_units(): Array.
class FakeBattleScene extends Node:
	var units: Array = []
	func _init() -> void:
		add_to_group(_GROUP_BATTLE_SCENE)
	func get_all_live_units() -> Array:
		return units


func _make_unit_data(max_hp: int = 100, max_mp: int = 100) -> UnitData:
	var d := UnitData.new()
	d.unit_id = &"auto_cast_test_unit"
	d.display_name = "AutoCastTestUnit"
	d.max_hp = max_hp
	d.max_mp = max_mp
	d.move_speed = 0  # static for deterministic tests
	d.armor_value = 0
	d.base_damage = 0
	d.attack_range = 1
	d.attack_interval = 999.0  # don't auto-attack during tests
	d.attack_type = GameEnums.AttackType.NORMAL
	d.armor_type = GameEnums.ArmorType.MEDIUM
	return d


func _spawn_unit(p_faction: int = 1, max_hp: int = 100, max_mp: int = 100, pos: Vector2 = Vector2.ZERO) -> UnitBase:
	var u := UnitBase.new()
	u.data = _make_unit_data(max_hp, max_mp)
	u.faction = p_faction
	add_child_autofree(u)
	(u as Node2D).global_position = pos
	# _ready() runs on add_child_autofree; mp gets initialized in UnitBase.
	u.current_mp = max_mp  # ensure full mp regardless of init order
	return u


func _attach_ability(u: UnitBase, ability_id: String, mp: int, cd: float, target_type: int,
		cast_range: int = 5, primary_value: float = 30.0, is_passive: bool = false,
		buff_id: StringName = &"") -> AbilityInstance:
	var data: AbilityData = AbilityData.new()
	data.ability_id = StringName(ability_id)
	data.display_name = ability_id
	data.max_level = 1
	data.mp_cost = PackedInt32Array([mp])
	data.cooldown_sec = PackedFloat32Array([cd])
	data.cast_range = cast_range
	data.target_type = target_type
	data.is_passive = is_passive
	data.primary_value = PackedFloat32Array([primary_value])
	data.secondary_value = PackedFloat32Array([0.0])
	data.duration_sec = PackedFloat32Array([0.0])
	# Add via registry public API. _ready() should have already created
	# the registry; if not (defensive), build a fresh one bound to u.
	if u.abilities == null:
		u.abilities = AbilityRegistry.new(u)
	var inst: AbilityInstance = u.abilities.add_ability(data, 1)
	if buff_id != &"":
		var buff := BuffData.new()
		buff.buff_id = buff_id
		data.applies_buffs = [buff]
	return inst


# ─── Tests ──────────────────────────────────────────────────────────────────

func test_self_target_ability_casts_when_ready() -> void:
	# SELF / NO_TARGET should cast without needing current_target.
	var caster := _spawn_unit(1, 100, 100)
	var inst := _attach_ability(caster, "buff_self", 0, 5.0, GameEnums.TargetType.SELF, 0)
	assert_true(inst.is_ready(), "precondition: ready")

	caster._tick_abilities(0.0)

	assert_false(inst.is_ready(), "auto-cast started cooldown")
	assert_almost_eq(inst.cooldown_remaining, 5.0, 0.001)


func test_passive_ability_never_auto_casts() -> void:
	var caster := _spawn_unit(1, 100, 100)
	var inst := _attach_ability(caster, "passive_aura", 0, 5.0,
			GameEnums.TargetType.NO_TARGET, 0, 30.0, true)
	# Passives report is_ready()==false (data.is_passive short-circuits),
	# so we don't assert that here — the point is auto-cast skips them.

	caster._tick_abilities(0.0)

	# Passives are skipped by auto-cast; cooldown should remain 0.
	assert_eq(inst.cooldown_remaining, 0.0,
			"passive should not be auto-cast (cooldown untouched)")


func test_on_cooldown_ability_skipped() -> void:
	var caster := _spawn_unit(1, 100, 100)
	var inst := _attach_ability(caster, "still_cooling", 0, 5.0,
			GameEnums.TargetType.SELF)
	inst.cooldown_remaining = 3.0  # not ready
	assert_false(inst.is_ready())

	caster._tick_abilities(0.0)

	# cooldown should keep ticking down, but never restart.
	assert_almost_eq(inst.cooldown_remaining, 3.0, 0.001,
			"tick(0) doesn't decrement, but no re-cast either")


func test_enemy_target_in_range_triggers_cast() -> void:
	var caster := _spawn_unit(1, 100, 100, Vector2.ZERO)
	var enemy := _spawn_unit(2, 100, 0, Vector2(50, 0))  # ~1.5 tiles away
	caster.set_target(enemy)
	var inst := _attach_ability(caster, "zap", 0, 5.0,
			GameEnums.TargetType.ENEMY, 5, 25.0)

	caster._tick_abilities(0.0)

	assert_false(inst.is_ready(), "should have cast — enemy in range, ready")
	assert_eq(enemy.current_hp, enemy.data.max_hp - 25, "damage applied")


func test_enemy_target_out_of_range_skipped() -> void:
	var caster := _spawn_unit(1, 100, 100, Vector2.ZERO)
	# 10 tiles = 320px, way past cast_range = 2 (= 64px).
	var enemy := _spawn_unit(2, 100, 0, Vector2(320, 0))
	caster.set_target(enemy)
	var inst := _attach_ability(caster, "shortzap", 0, 5.0,
			GameEnums.TargetType.ENEMY, 2, 25.0)

	caster._tick_abilities(0.0)

	assert_eq(inst.cooldown_remaining, 0.0,
			"enemy out of range — no cast")
	assert_eq(enemy.current_hp, enemy.data.max_hp, "no damage dealt")


func test_ally_heal_picks_lowest_hp_friendly() -> void:
	# Build a fake battle scene exposing get_all_live_units().
	var scene := FakeBattleScene.new()
	add_child_autofree(scene)

	var caster := _spawn_unit(1, 100, 100, Vector2.ZERO)
	var ally_full := _spawn_unit(1, 100, 0, Vector2(40, 0))
	var ally_hurt := _spawn_unit(1, 100, 0, Vector2(60, 0))
	ally_full.current_hp = 100
	ally_hurt.current_hp = 30  # 30% hp, lowest
	scene.units = [caster, ally_full, ally_hurt]

	var inst := _attach_ability(caster, "ally_heal", 0, 5.0,
			GameEnums.TargetType.ALLY, 5, 40.0)

	caster._tick_abilities(0.0)

	assert_false(inst.is_ready(), "should have cast on lowest-HP ally")
	assert_eq(ally_hurt.current_hp, 70, "lowest-HP ally healed +40")
	assert_eq(ally_full.current_hp, 100, "full-HP ally untouched")


func test_ally_only_excludes_self_when_self_is_lowest() -> void:
	# ALLY (not ALLY_INCLUDING_SELF) must skip the caster even if they're hurt.
	var scene := FakeBattleScene.new()
	add_child_autofree(scene)

	var caster := _spawn_unit(1, 100, 100, Vector2.ZERO)
	caster.current_hp = 10  # caster is critical
	var ally := _spawn_unit(1, 100, 0, Vector2(40, 0))
	ally.current_hp = 100  # ally is full
	scene.units = [caster, ally]

	var inst := _attach_ability(caster, "ally_only_heal", 0, 5.0,
			GameEnums.TargetType.ALLY, 5, 40.0)

	caster._tick_abilities(0.0)

	# No wounded *non-self* allies → no cast.
	assert_eq(inst.cooldown_remaining, 0.0,
			"ALLY excludes self; no other wounded allies → no cast")
	assert_eq(caster.current_hp, 10, "caster hp unchanged")
	assert_eq(ally.current_hp, 100, "ally hp unchanged")


func test_ally_including_self_heals_caster_when_only_wounded() -> void:
	# ALLY_INCLUDING_SELF should let the caster heal themselves.
	var scene := FakeBattleScene.new()
	add_child_autofree(scene)

	var caster := _spawn_unit(1, 100, 100, Vector2.ZERO)
	caster.current_hp = 50
	scene.units = [caster]

	var inst := _attach_ability(caster, "self_or_ally_heal", 0, 5.0,
			GameEnums.TargetType.ALLY_INCLUDING_SELF, 5, 30.0)

	caster._tick_abilities(0.0)

	assert_false(inst.is_ready(), "auto-cast self-heal triggered")
	assert_eq(caster.current_hp, 80, "caster healed +30")
