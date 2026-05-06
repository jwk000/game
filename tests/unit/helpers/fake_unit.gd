extends Node2D
class_name FakeUnit
##
## Minimal Node2D stand-in for UnitBase used by combat unit tests.
##
## Provides the duck-typed surface that AttackResolver / SplashResolver /
## Projectile depend on: `data` (UnitData), `faction` (int), `is_alive()`,
## `take_damage(amount, source)`. Avoids needing the full CharacterBody2D +
## visuals + cooldown stack of the real UnitBase.
##
## Usage in tests:
##   var u := FakeUnit.new()
##   u.faction = 1
##   u.data = make_data()
##   u.global_position = Vector2(100, 0)
##   add_child_autofree(u)

var data: UnitData = null
var faction: int = 0
var current_hp: int = 0
var current_mp: int = 0  # Used by AbilityInstance MP-cost validation tests
var buffs: BuffManager = null  # Optional BuffManager (set by tests that exercise buff application)
var damage_log: Array = []  # Array of [amount, source]
var _alive: bool = true


func is_alive() -> bool:
	return _alive


func take_damage(amount: int, source) -> void:
	if not _alive:
		return
	damage_log.append([amount, source])
	current_hp = max(0, current_hp - amount)
	if current_hp <= 0:
		_alive = false


# Used by BuffManager periodic-effect application (HOT).
func heal(amount: int, _source = null) -> void:
	if not _alive or amount <= 0:
		return
	var max_hp: int = data.max_hp if data != null else current_hp + amount
	current_hp = min(max_hp, current_hp + amount)


func kill() -> void:
	_alive = false
	current_hp = 0


func _ready() -> void:
	if data != null and current_hp == 0:
		current_hp = data.max_hp
	if data != null and current_mp == 0:
		current_mp = data.max_mp


static func make_data(
		max_hp: int = 100,
		base_dmg: int = 10,
		attack_type: int = 0,
		armor_type: int = 0,
		armor_value: int = 0,
		atk_range: int = 1,
		splash: float = 0.0,
) -> UnitData:
	var d := UnitData.new()
	d.unit_id = "test_unit"
	d.display_name = "Test Unit"
	d.max_hp = max_hp
	d.max_mp = 0
	d.base_damage = base_dmg
	d.damage_variance = 0  # deterministic
	d.attack_type = attack_type
	d.attack_range = atk_range
	d.attack_interval = 1.0
	d.splash_radius = splash
	d.armor_type = armor_type
	d.armor_value = armor_value
	d.move_speed = 0
	d.collision_radius = 8
	return d
