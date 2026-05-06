@tool
extends Node2D
class_name MeleeSwing
##
## Short-lived visual that draws a melee attack arc/slash and then frees itself.
##
## Damage is applied INSTANTLY by the caller (UnitBase) before spawning this node.
## This is purely a visual indicator that an attack happened, intended to make
## ColorRect-vs-ColorRect combat readable until real animations replace it (T103).
##
## Typical lifetime: 0.15 seconds. Owner: BattleScene (parent), positioned at
## the impact point (defender's position).

const LIFETIME_SEC: float = 0.15
const ARC_RADIUS_PX: float = 22.0
const ARC_WIDTH_PX: float = 3.0

var _elapsed: float = 0.0
var _swing_color: Color = Color(1.0, 1.0, 1.0, 0.9)
var _swing_angle: float = 0.0


func setup(p_color: Color = Color(1.0, 1.0, 1.0, 0.9), p_angle: float = 0.0) -> void:
	_swing_color = p_color
	_swing_angle = p_angle
	rotation = p_angle


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= LIFETIME_SEC:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	# Fade out over lifetime.
	var t: float = _elapsed / LIFETIME_SEC
	var alpha: float = (1.0 - t) * _swing_color.a
	var c: Color = Color(_swing_color.r, _swing_color.g, _swing_color.b, alpha)

	# Draw an arc spanning -45° to +45° on local +X (front of attacker direction).
	var start_angle: float = -PI * 0.25
	var end_angle: float = PI * 0.25
	var point_count: int = 12
	var pts: PackedVector2Array = PackedVector2Array()
	for i in range(point_count + 1):
		var a: float = lerpf(start_angle, end_angle, float(i) / float(point_count))
		pts.append(Vector2(cos(a), sin(a)) * ARC_RADIUS_PX)
	draw_polyline(pts, c, ARC_WIDTH_PX)
