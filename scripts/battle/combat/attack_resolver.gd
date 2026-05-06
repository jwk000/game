extends RefCounted
class_name AttackResolver
##
## Dispatches a unit's attack to one of three visual representations based on
## attack profile: MELEE (instant + swing), RANGED single-target (Projectile),
## or RANGED splash (Projectile + SplashResolver).
##
## Decoupled from UnitBase so it can be unit-tested without scene tree.
##
## Usage:
##   var resolver := AttackResolver.new(host_node)
##   resolver.execute_attack(attacker, target)
##
## host_node is where Projectile / MeleeSwing nodes are added (typically the
## BattleScene). When host_node is null, falls back to instant damage with
## NO visual (useful for headless tests).

## v0.0.5: alias to HexGrid canonical tile size so resolver scales when grid scales.
const TILE_SIZE_PX: float = HexGrid.DEFAULT_TILE_SIZE
const MELEE_THRESHOLD_RANGE: int = 1

const PROJECTILE_SCRIPT: GDScript = preload("res://scripts/battle/combat/projectile.gd")
const MELEE_SWING_SCRIPT: GDScript = preload("res://scripts/battle/combat/melee_swing.gd")

var _host: Node = null
var _projectile_speed: float = 800.0


func _init(p_host: Node = null, p_projectile_speed: float = 800.0) -> void:
	_host = p_host
	_projectile_speed = max(1.0, p_projectile_speed)


func is_melee(attacker_data: UnitData) -> bool:
	if attacker_data == null:
		return true
	return attacker_data.attack_range <= MELEE_THRESHOLD_RANGE


func is_splash(attacker_data: UnitData) -> bool:
	if attacker_data == null:
		return false
	return attacker_data.splash_radius > 0.0


func execute_attack(attacker: Node, target: Node) -> Dictionary:
	# Returns a dict describing what happened, mostly for tests / logging:
	#   { "kind": "melee" | "ranged" | "splash" | "noop",
	#     "damage": int, "projectile": Projectile | null }
	if attacker == null or target == null:
		return {"kind": "noop", "damage": 0, "projectile": null}

	var atk_data: UnitData = attacker.data if "data" in attacker else null
	var tgt_data: UnitData = target.data if "data" in target else null
	if atk_data == null or tgt_data == null:
		return {"kind": "noop", "damage": 0, "projectile": null}

	if is_melee(atk_data):
		return _execute_melee(attacker, target, atk_data, tgt_data)

	if is_splash(atk_data):
		return _execute_splash(attacker, target, atk_data)

	return _execute_ranged(attacker, target, atk_data, tgt_data)


func _execute_melee(attacker: Node, target: Node, atk_data: UnitData,
		tgt_data: UnitData) -> Dictionary:
	var dmg: int = atk_data.compute_damage_to(tgt_data.armor_type, tgt_data.armor_value)
	if target.has_method("take_damage"):
		target.take_damage(dmg, attacker)
	_spawn_melee_swing(attacker, target)
	return {"kind": "melee", "damage": dmg, "projectile": null}


func _execute_ranged(attacker: Node, target: Node, atk_data: UnitData,
		tgt_data: UnitData) -> Dictionary:
	var dmg: int = atk_data.compute_damage_to(tgt_data.armor_type, tgt_data.armor_value)
	var faction: int = attacker.faction if "faction" in attacker else 0
	var payload := ProjectilePayload.new(
		attacker, atk_data, dmg, atk_data.attack_type, 0.0, faction
	)
	var proj: Node2D = _spawn_projectile(attacker, target, payload, _ranged_color(atk_data))
	if proj == null:
		# Headless / no host: apply damage immediately with no visual.
		# (Projectile node would normally do this on _on_hit.)
		if target.has_method("take_damage"):
			target.take_damage(dmg, attacker)
	# Note: damage on hit is now resolved INSIDE Projectile._on_hit so we don't
	# depend on this resolver's RefCounted lifetime (the resolver is a local var
	# in UnitBase._perform_attack and gets GC'd before the projectile lands).
	return {"kind": "ranged", "damage": dmg, "projectile": proj}


func _execute_splash(attacker: Node, target: Node, atk_data: UnitData) -> Dictionary:
	var faction: int = attacker.faction if "faction" in attacker else 0
	var damage_for_record: int = atk_data.roll_attack_damage()
	var payload := ProjectilePayload.new(
		attacker, atk_data, damage_for_record, atk_data.attack_type,
		atk_data.splash_radius, faction
	)
	var proj: Node2D = _spawn_projectile(attacker, target, payload, _splash_color(atk_data))
	if proj == null:
		# Headless: resolve splash immediately at target position.
		_resolve_splash_at(target.global_position, payload, attacker)
	# Damage on impact is resolved INSIDE Projectile._on_hit (lifetime-safe).
	return {"kind": "splash", "damage": damage_for_record, "projectile": proj}


func _spawn_projectile(attacker: Node, target: Node, payload: ProjectilePayload,
		color: Color) -> Node2D:
	if _host == null or not is_instance_valid(_host):
		return null
	if not _host is Node:
		return null
	var proj := PROJECTILE_SCRIPT.new() as Node2D
	proj.global_position = attacker.global_position
	proj.setup(payload, target, target.global_position, _projectile_speed, color)
	_host.add_child(proj)
	return proj


func _spawn_melee_swing(attacker: Node, target: Node) -> void:
	if _host == null or not is_instance_valid(_host):
		return
	var swing := MELEE_SWING_SCRIPT.new() as Node2D
	# Position halfway between attacker and target so the arc reads as contact.
	var midpoint: Vector2 = (attacker.global_position + target.global_position) * 0.5
	swing.global_position = midpoint
	var dir: Vector2 = target.global_position - attacker.global_position
	var angle: float = dir.angle() if dir.length_squared() > 0.0 else 0.0
	swing.setup(_melee_color(attacker), angle)
	_host.add_child(swing)


func _resolve_splash_at(hit_pos: Vector2, payload: ProjectilePayload, _attacker: Node) -> void:
	# Used by headless splash path only (when no Projectile is spawned).
	# When a Projectile IS spawned, it self-resolves splash via SplashResolver.
	if _host == null or not is_instance_valid(_host):
		return
	var candidates: Array = _gather_unit_candidates()
	var radius_px: float = SplashResolver.tiles_to_px(payload.splash_radius)
	SplashResolver.resolve(
		hit_pos, radius_px, payload.faction, payload.attacker_data, candidates
	)


func _gather_unit_candidates() -> Array:
	var candidates: Array = []
	if _host == null:
		return candidates
	# Preferred: BattleScene maintains a _units array.
	if "_units" in _host:
		var units: Variant = _host.get("_units")
		if units is Array:
			for u in units:
				if u != null and is_instance_valid(u):
					candidates.append(u)
			return candidates
	# Fallback: scan group "units".
	if _host.has_method("get_tree") and _host.get_tree() != null:
		var tree_units: Array = _host.get_tree().get_nodes_in_group("units")
		for u in tree_units:
			if u != null and is_instance_valid(u):
				candidates.append(u)
	return candidates


func _ranged_color(atk_data: UnitData) -> Color:
	# Hint by damage type for readability.
	match atk_data.attack_type:
		0: return Color(0.95, 0.85, 0.3, 1.0)  # NORMAL: yellow
		1: return Color(0.9, 0.95, 1.0, 1.0)   # PIERCING: white-blue (arrow)
		2: return Color(0.5, 0.4, 1.0, 1.0)    # MAGIC: purple
		3: return Color(0.95, 0.5, 0.2, 1.0)   # SIEGE: orange (rock)
		_: return Color(0.95, 0.85, 0.3, 1.0)


func _splash_color(atk_data: UnitData) -> Color:
	if atk_data.attack_type == 3:
		return Color(0.95, 0.5, 0.2, 1.0)  # Catapult orange
	return Color(1.0, 0.4, 0.2, 1.0)  # Generic explosive


func _melee_color(attacker: Node) -> Color:
	# Slight tint by attacker faction: friendly = light blue, enemy = orange-red.
	var faction: int = attacker.faction if "faction" in attacker else 0
	match faction:
		1: return Color(0.85, 0.95, 1.0, 0.9)  # FRIENDLY
		2: return Color(1.0, 0.7, 0.6, 0.9)    # ENEMY
		_: return Color(1.0, 1.0, 1.0, 0.9)
