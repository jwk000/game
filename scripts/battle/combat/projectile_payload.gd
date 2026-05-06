extends RefCounted
class_name ProjectilePayload
##
## Snapshot of attack data carried by a Projectile from launch to impact.
## Decouples projectile flight from attacker (attacker may die mid-flight).

var attacker: Node = null
var attacker_data: UnitData = null
var damage: int = 0
var attack_type: int = 0
var splash_radius: float = 0.0
var faction: int = 0


func _init(p_attacker: Node = null, p_attacker_data: UnitData = null,
		p_damage: int = 0, p_attack_type: int = 0,
		p_splash_radius: float = 0.0, p_faction: int = 0) -> void:
	attacker = p_attacker
	attacker_data = p_attacker_data
	damage = p_damage
	attack_type = p_attack_type
	splash_radius = p_splash_radius
	faction = p_faction


func is_splash() -> bool:
	return splash_radius > 0.0
