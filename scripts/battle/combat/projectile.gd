@tool
extends Node2D
class_name Projectile
##
## Projectile - flying attack visual that travels from a source position to a target
## position (or moving target unit) and resolves damage on impact.
##
## Used by RANGED units (attack_range > 1). For SPLASH units, set splash_radius > 0
## and provide a SplashResolver via splash_resolver_factory.
##
## Lifecycle:
##   1. spawn(from, target_unit_or_pos, payload) — caller (UnitBase) instantiates
##   2. _physics_process drives travel toward target each frame
##   3. on hit (distance < HIT_THRESHOLD or target_unit died) → resolve damage → queue_free
##
## Visual: M1 placeholder is a colored circle. M2 will swap to sprite/animation.

const HIT_THRESHOLD_PX: float = 8.0
const MAX_LIFETIME_SEC: float = 5.0
const PLACEHOLDER_RADIUS: float = 4.0

signal projectile_hit(payload: ProjectilePayload, hit_position: Vector2)
signal projectile_expired()

var payload: ProjectilePayload = null
var _target_unit: Node2D = null
var _target_pos: Vector2 = Vector2.ZERO
var _speed_px_per_sec: float = 800.0
var _elapsed: float = 0.0
var _placeholder_color: Color = Color(0.95, 0.85, 0.3, 1.0)


func setup(p_payload: ProjectilePayload, p_target_unit: Node2D, p_target_pos: Vector2,
		p_speed: float = 800.0, p_color: Color = Color(0.95, 0.85, 0.3, 1.0)) -> void:
	payload = p_payload
	_target_unit = p_target_unit
	_target_pos = p_target_pos
	_speed_px_per_sec = max(1.0, p_speed)
	_placeholder_color = p_color


func _ready() -> void:
	queue_redraw()


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= MAX_LIFETIME_SEC:
		projectile_expired.emit()
		queue_free()
		return

	var aim_pos: Vector2 = _resolve_aim_position()
	var to_target: Vector2 = aim_pos - global_position
	var dist: float = to_target.length()

	if dist <= HIT_THRESHOLD_PX:
		_on_hit(aim_pos)
		return

	var step: float = _speed_px_per_sec * delta
	if step >= dist:
		global_position = aim_pos
		_on_hit(aim_pos)
		return

	global_position += to_target.normalized() * step
	rotation = to_target.angle()


func _resolve_aim_position() -> Vector2:
	# Track moving target if still alive; else fall back to last known position.
	if _target_unit != null and is_instance_valid(_target_unit) and _target_unit.has_method("is_alive"):
		var alive: bool = _target_unit.call("is_alive")
		if alive:
			return _target_unit.global_position
	return _target_pos


func _on_hit(hit_pos: Vector2) -> void:
	# Resolve damage HERE so we don't depend on the spawning resolver's lifetime.
	# The spawner (AttackResolver) is a RefCounted local var that may have been
	# GC'd by the time we reach this callback. Payload carries everything needed.
	if payload != null:
		if payload.is_splash():
			_resolve_splash_damage(hit_pos)
		else:
			_resolve_single_damage()
	# Emit signal AFTER damage applied, in case listeners want to inspect outcome
	# (VFX hooks, audio cues, achievement counters).
	projectile_hit.emit(payload, hit_pos)
	queue_free()


func _resolve_single_damage() -> void:
	if _target_unit == null or not is_instance_valid(_target_unit):
		return
	if _target_unit.has_method("is_alive") and not _target_unit.call("is_alive"):
		return
	if _target_unit.has_method("take_damage"):
		_target_unit.take_damage(payload.damage, payload.attacker)


func _resolve_splash_damage(hit_pos: Vector2) -> void:
	if payload.attacker_data == null:
		return
	var radius_px: float = SplashResolver.tiles_to_px(payload.splash_radius)
	if radius_px <= 0.0:
		return
	var candidates: Array = _gather_splash_candidates()
	if candidates.is_empty():
		return
	SplashResolver.resolve(
		hit_pos, radius_px, payload.faction,
		payload.attacker_data, candidates
	)


func _gather_splash_candidates() -> Array:
	# Project navigates up from its parent (BattleScene typically) to find units.
	# Falls back to scanning the "units" group if BattleScene doesn't expose _units.
	var candidates: Array = []
	var host: Node = get_parent()
	if host != null:
		if "_units" in host:
			var units: Variant = host.get("_units")
			if units is Array:
				for u in units:
					if u != null and is_instance_valid(u):
						candidates.append(u)
				return candidates
	# Fallback: scan group "units" via tree.
	var tree: SceneTree = get_tree()
	if tree != null:
		for u in tree.get_nodes_in_group("units"):
			if u != null and is_instance_valid(u):
				candidates.append(u)
	return candidates


func _draw() -> void:
	draw_circle(Vector2.ZERO, PLACEHOLDER_RADIUS, _placeholder_color)
	# Trail line for visual clarity (4px back along facing).
	var trail_back: Vector2 = Vector2(-PLACEHOLDER_RADIUS * 2.0, 0.0)
	draw_line(Vector2.ZERO, trail_back, _placeholder_color, 1.5)
