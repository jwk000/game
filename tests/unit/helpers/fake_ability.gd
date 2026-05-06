extends RefCounted
class_name FakeAbility
##
## Static helpers to construct AbilityData / BuffData fixtures for ability and
## buff unit tests. Keeps test files terse and consistent.
##

static func make_ability(
		ability_id: String = "test_ability",
		mp_cost: int = 0,
		cooldown: float = 5.0,
		cast_range: int = 0,
		target_type: int = 6,  # GameEnums.TargetType.NO_TARGET
		is_passive: bool = false,
) -> AbilityData:
	var a := AbilityData.new()
	a.ability_id = StringName(ability_id)
	a.display_name = ability_id
	a.max_level = 1
	a.mp_cost = PackedInt32Array([mp_cost])
	a.cooldown_sec = PackedFloat32Array([cooldown])
	a.cast_range = cast_range
	a.target_type = target_type
	a.is_passive = is_passive
	a.primary_value = PackedFloat32Array([0.0])
	a.secondary_value = PackedFloat32Array([0.0])
	a.duration_sec = PackedFloat32Array([0.0])
	return a
