extends Node2D
class_name SkeletalUnitRig
##
## v0.0.6 — Configuration-driven 2D skeletal animation system.
##
## Reads a `rig.json` describing:
##   - bones: hierarchical skeleton (torso → arm → weapon, etc.)
##           each with anchor (where this bone sits in rig space),
##           pivot (rotation center inside the bone's local sprite),
##           and z (draw order).
##   - animations: keyframe arrays, one track per `bone.property`.
##                 Tracks supported (linear lerp between keyframes):
##                   - `<bone>.rotation`   — degrees, applied to the bone's
##                                            transform (rotates around pivot)
##                   - `<bone>.x_offset`   — pixels, additive to anchor.x
##                   - `<bone>.y_offset`   — pixels, additive to anchor.y
##                   - `<bone>.scale_x`    — multiplier, default 1.0
##                   - `<bone>.scale_y`    — multiplier, default 1.0
##
## Bone visuals are flexible:
##   1. If `art/units_skeletal/{race}/{unit_id}/parts/{bone_name}.png` exists
##      → load as Sprite2D (production path).
##   2. Otherwise → fall back to a coloured ColorRect placeholder (PoC path,
##      lets us validate runtime without art assets).
##
## Public API mirrors AnimatedSprite2D semantics so UnitBase can swap renderers:
##   .play(anim_name: StringName)        # idle/walk/attack/death
##   .stop()
##   .is_playing() -> bool
##   .current_animation: StringName
##   signal animation_finished(anim_name)
##
## ── Why not Spine/DragonBones? ───────────────────────────────────────────
## Both are external editors with paid licences (Spine) or unstable Godot 4
## runtimes (DragonBones community ports). For a top-down 2D wargame with
## chibi proportions, full skeletal IK is overkill. Six bones with linear
## keyframe interpolation reads as smooth animation at 60fps and stays
## entirely under our (AI) control: every visual decision lives in JSON.

# ─── Configuration ──────────────────────────────────────────────────────────

## Path to the rig JSON file. Loaded in `_ready`. Can be changed via
## `load_rig(path)` at runtime (e.g. when respawning into a different unit).
@export_file("*.json") var rig_path: String = "res://data/rigs/human_basic_v1.json"

## If true, on `_ready` we play the `idle` animation immediately. Set false
## when you want manual control (e.g. unit tests).
@export var auto_play_idle: bool = true

## Race + unit_id: used to find part PNGs at
## `art/units_skeletal/{race_lower}/{unit_id}/parts/{bone_name}.png`.
## If either is empty, we skip art lookup and use ColorRect placeholders.
@export var race: String = ""           # e.g. "human"
@export var unit_id: String = ""        # e.g. "h1_squire"

## When set true, draws bone pivots as small dots and a body-frame outline.
## Intended for the dev preview scene only; UnitBase leaves this off.
@export var debug_draw: bool = false


# ─── Runtime state ──────────────────────────────────────────────────────────

var _rig_data: Dictionary = {}
var _bones: Dictionary = {}                # bone_name → Node2D (created from JSON `bones`)
var _bone_defs: Dictionary = {}            # bone_name → JSON bone descriptor (anchor/pivot/z)
var _animations: Dictionary = {}           # anim_name → JSON animation block
var _current_anim: StringName = &""
var _anim_time: float = 0.0
var _anim_playing: bool = false
var _anim_loop: bool = false

signal animation_finished(anim_name: StringName)


# ─── Lifecycle ──────────────────────────────────────────────────────────────

func _ready() -> void:
	if rig_path != "":
		load_rig(rig_path)
	if auto_play_idle and _animations.has("idle"):
		play(&"idle")


func _process(delta: float) -> void:
	if not _anim_playing:
		return
	_anim_time += delta
	var anim: Dictionary = _animations[_current_anim]
	var dur: float = float(anim.get("duration", 1.0))
	if _anim_time >= dur:
		if _anim_loop:
			# Wrap around. (Skip multi-loop catch-up; tiny dt overshoots are fine.)
			_anim_time = fmod(_anim_time, dur)
		else:
			_anim_time = dur
			_anim_playing = false
			_apply_animation_at_time(dur)
			animation_finished.emit(_current_anim)
			return
	_apply_animation_at_time(_anim_time)


# ─── Public API ─────────────────────────────────────────────────────────────

## Load (or reload) a rig from JSON. Rebuilds bone hierarchy from scratch.
func load_rig(path: String) -> void:
	# Wipe any previous bones — happens when we switch unit type or reload
	# during dev iteration.
	for b in _bones.values():
		b.queue_free()
	_bones.clear()
	_bone_defs.clear()
	_animations.clear()
	_rig_data.clear()
	_current_anim = &""
	_anim_playing = false

	if not FileAccess.file_exists(path):
		push_error("[SkeletalUnitRig] rig file missing: %s" % path)
		return

	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	var raw: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("[SkeletalUnitRig] rig JSON parse failed: %s" % path)
		return
	_rig_data = parsed

	_animations = _rig_data.get("animations", {})
	_bone_defs = _rig_data.get("bones", {})

	_build_bone_nodes()


## Play a named animation. Restarts time to 0 even if same anim is already
## playing (callers should check `current_animation` if they want skip-on-same
## semantics — this matches AnimatedSprite2D.play() default behaviour).
func play(anim_name: StringName) -> void:
	if not _animations.has(anim_name):
		push_warning("[SkeletalUnitRig] unknown animation: %s" % anim_name)
		return
	_current_anim = anim_name
	_anim_time = 0.0
	_anim_playing = true
	_anim_loop = bool(_animations[anim_name].get("loop", false))
	_apply_animation_at_time(0.0)


func stop() -> void:
	_anim_playing = false


func is_playing() -> bool:
	return _anim_playing


func get_current_animation() -> StringName:
	return _current_anim


# ─── Bone construction ──────────────────────────────────────────────────────

## Build child Node2D for each bone, set their parent according to JSON
## hierarchy. Each bone is a Node2D whose `position` = anchor (relative to
## parent) and whose first child is the visual (Sprite2D or ColorRect).
##
## Coordinate convention: rig.json uses pixel coordinates with rig-frame
## origin at top-left of the unit's bounding box. We translate this into
## Godot-friendly local coords by subtracting the rig anchor (foot-center)
## from each bone's anchor — so the bone hierarchy "stands on" Node2D(0,0).
func _build_bone_nodes() -> void:
	var rig_anchor: Vector2 = _to_v2(_rig_data.get("anchor", [0, 0]))
	# First pass: create nodes. Two-pass needed because parent may appear
	# after child in dictionary iteration order (JSON dict order is not
	# guaranteed to be hierarchical).
	for bone_name in _bone_defs.keys():
		var b: Dictionary = _bone_defs[bone_name]
		var node: Node2D = Node2D.new()
		node.name = bone_name
		node.z_index = int(b.get("z", 0))
		_bones[bone_name] = node

	# Second pass: parent + position + visual.
	for bone_name in _bone_defs.keys():
		var b: Dictionary = _bone_defs[bone_name]
		var node: Node2D = _bones[bone_name]
		var parent_name: Variant = b.get("parent", null)
		var anchor: Vector2 = _to_v2(b.get("anchor", [0, 0])) - rig_anchor
		var pivot: Vector2 = _to_v2(b.get("pivot", b.get("anchor", [0, 0]))) - rig_anchor

		if parent_name == null or parent_name == "":
			# Root bone: parent it to self (the SkeletalUnitRig node).
			add_child(node)
			node.position = anchor
		else:
			var parent_node: Node2D = _bones.get(parent_name, null)
			if parent_node == null:
				push_warning(
					"[SkeletalUnitRig] bone %s parent %s not found, attaching to root"
					% [bone_name, parent_name])
				add_child(node)
				node.position = anchor
			else:
				parent_node.add_child(node)
				# Position relative to parent's anchor, NOT to rig origin —
				# child anchor minus parent anchor gives local offset.
				var parent_anchor_world: Vector2 = _to_v2(
					_bone_defs[parent_name].get("anchor", [0, 0])) - rig_anchor
				node.position = anchor - parent_anchor_world

		# Pivot offset: visual must be drawn so that the pivot point ends up
		# at the bone node's local origin. We achieve this by offsetting the
		# child sprite's `position` by -(pivot - anchor) within the bone.
		var pivot_offset: Vector2 = pivot - anchor
		var visual: Node2D = _build_visual(bone_name, pivot_offset)
		node.add_child(visual)


## Returns a visual Node2D for the bone — either a real Sprite2D from
## art/units_skeletal/, or a coloured ColorRect placeholder.
##
## Sprite scale: AI-generated parts come at ~600-800px after auto-crop,
## but the rig's bone layout is calibrated for ~14-80px placeholder sizes
## (see `_placeholder_size_for_bone`). To avoid bones overlapping each
## other or busting out of the unit's bounding box, we scale each Sprite2D
## down so its rendered height matches the placeholder height for that
## bone. This keeps `units-art-spec.md` calibration intact without
## requiring per-unit JSON tweaks.
func _build_visual(bone_name: String, pivot_offset: Vector2) -> Node2D:
	var sprite_path := _resolve_part_image_path(bone_name)
	if sprite_path != "" and ResourceLoader.exists(sprite_path):
		var s: Sprite2D = Sprite2D.new()
		var tex: Texture2D = load(sprite_path) as Texture2D
		s.texture = tex
		s.centered = true   # texture centered on its parent (the bone Node2D)
		# Auto-scale: target height = placeholder height for this bone.
		var target_h: float = _placeholder_size_for_bone(bone_name).y
		var tex_h: float = float(tex.get_height())
		if tex_h > 0:
			var k: float = target_h / tex_h
			s.scale = Vector2(k, k)
		# pivot_offset shifts the sprite so the bone's pivot lands on the
		# Node2D origin. For real art this is what aligns shoulders to the
		# torso joint position; for placeholders it's a no-op since pivot ==
		# anchor.
		s.position = -pivot_offset
		return s

	# Fallback: colored ColorRect for PoC. Sized roughly per bone type.
	var size: Vector2 = _placeholder_size_for_bone(bone_name)
	var color: Color = _placeholder_color_for_bone(bone_name)
	var rect: ColorRect = ColorRect.new()
	rect.size = size
	rect.color = color
	# Center the rect on the bone, then apply pivot offset.
	rect.position = -size * 0.5 - pivot_offset
	# ColorRect is a Control, but Godot 4 lets us nest Controls under Node2D.
	# Wrap in a Node2D so rotation works as expected (Controls don't rotate
	# the same way). We use a Node2D + ColorRect to keep the rest of the
	# rig hierarchy consistent.
	var wrapper: Node2D = Node2D.new()
	wrapper.add_child(rect)
	return wrapper


## PoC heuristic: torso big rectangle, arms/legs slim, weapon long+thin.
## These are pixel sizes only; replaced when real PNGs ship.
func _placeholder_size_for_bone(bone_name: String) -> Vector2:
	match bone_name:
		"torso":     return Vector2(50, 80)   # body + head bundled
		"arm_left", "arm_right": return Vector2(14, 50)
		"leg_left", "leg_right": return Vector2(16, 50)
		"weapon":    return Vector2(8, 40)
	return Vector2(20, 20)


func _placeholder_color_for_bone(bone_name: String) -> Color:
	# Iron Pact human palette nod, distinct hues per part for debug clarity.
	match bone_name:
		"torso":     return Color(0.31, 0.36, 0.45)   # steel grey-blue
		"arm_left":  return Color(0.45, 0.50, 0.58)   # lighter grey
		"arm_right": return Color(0.40, 0.45, 0.52)   # slightly darker (asymmetry)
		"leg_left":  return Color(0.27, 0.30, 0.36)   # dark grey
		"leg_right": return Color(0.27, 0.30, 0.36)
		"weapon":    return Color(0.85, 0.85, 0.90)   # silver
	return Color(0.5, 0.5, 0.5)


func _resolve_part_image_path(bone_name: String) -> String:
	if race == "" or unit_id == "":
		return ""
	return "res://art/units_skeletal/%s/%s/parts/%s.png" % [
		race.to_lower(), unit_id, bone_name,
	]


# ─── Animation evaluation ───────────────────────────────────────────────────

func _apply_animation_at_time(t: float) -> void:
	# Reset every bone to its rest state, then layer track values on top.
	# (Equivalent to "additive on top of bind pose"; missing tracks → rest.)
	_reset_to_rest_pose()

	var anim: Dictionary = _animations[_current_anim]
	var tracks: Dictionary = anim.get("tracks", {})
	for track_name in tracks.keys():
		var keyframes: Array = tracks[track_name]
		var v: float = _evaluate_track(keyframes, t)
		_apply_track(track_name, v)


## Linear interpolation across `[time, value]` keyframe pairs.
## Keyframes are expected to be sorted by time in the JSON; we trust that
## but clamp to [first, last] outside the range.
func _evaluate_track(keyframes: Array, t: float) -> float:
	if keyframes.is_empty():
		return 0.0
	if t <= float(keyframes[0][0]):
		return float(keyframes[0][1])
	if t >= float(keyframes[keyframes.size() - 1][0]):
		return float(keyframes[keyframes.size() - 1][1])
	for i in range(keyframes.size() - 1):
		var t0: float = float(keyframes[i][0])
		var t1: float = float(keyframes[i + 1][0])
		if t >= t0 and t <= t1:
			var v0: float = float(keyframes[i][1])
			var v1: float = float(keyframes[i + 1][1])
			if t1 - t0 < 1e-6:
				return v1
			var alpha: float = (t - t0) / (t1 - t0)
			return lerp(v0, v1, alpha)
	return float(keyframes[keyframes.size() - 1][1])


## Apply a single track value to the named bone+property.
func _apply_track(track_name: String, value: float) -> void:
	var dot: int = track_name.find(".")
	if dot < 0:
		push_warning("[SkeletalUnitRig] malformed track name: %s" % track_name)
		return
	var bone_name: String = track_name.substr(0, dot)
	var prop: String = track_name.substr(dot + 1)
	var node: Node2D = _bones.get(bone_name, null)
	if node == null:
		return

	match prop:
		"rotation":
			node.rotation_degrees = value
		"x_offset":
			node.position.x = _bone_rest_pos(bone_name).x + value
		"y_offset":
			node.position.y = _bone_rest_pos(bone_name).y + value
		"scale_x":
			var s: Vector2 = node.scale
			s.x = value
			node.scale = s
		"scale_y":
			var s2: Vector2 = node.scale
			s2.y = value
			node.scale = s2
		_:
			push_warning("[SkeletalUnitRig] unknown track property: %s" % prop)


## Reset all bone transforms to their rest pose (rotation=0, scale=1,
## position=anchor-derived). Called every frame before applying tracks so
## that animations behave as absolute values, not deltas.
func _reset_to_rest_pose() -> void:
	for bone_name in _bones.keys():
		var node: Node2D = _bones[bone_name]
		node.rotation_degrees = 0.0
		node.scale = Vector2.ONE
		node.position = _bone_rest_pos(bone_name)


## Returns the bone's local rest position (computed from anchor +
## parent.anchor relationship — same logic as in `_build_bone_nodes`).
## Cached lookup would be a tiny perf win; not worth the complexity yet.
func _bone_rest_pos(bone_name: String) -> Vector2:
	var b: Dictionary = _bone_defs.get(bone_name, {})
	var rig_anchor: Vector2 = _to_v2(_rig_data.get("anchor", [0, 0]))
	var anchor: Vector2 = _to_v2(b.get("anchor", [0, 0])) - rig_anchor
	var parent_name: Variant = b.get("parent", null)
	if parent_name == null or parent_name == "":
		return anchor
	var parent_b: Dictionary = _bone_defs.get(parent_name, {})
	var parent_anchor: Vector2 = _to_v2(
		parent_b.get("anchor", [0, 0])) - rig_anchor
	return anchor - parent_anchor


# ─── Helpers ────────────────────────────────────────────────────────────────

func _to_v2(arr: Variant) -> Vector2:
	if arr is Array and arr.size() >= 2:
		return Vector2(float(arr[0]), float(arr[1]))
	if arr is Vector2:
		return arr
	return Vector2.ZERO


# ─── Debug draw ─────────────────────────────────────────────────────────────

func _draw() -> void:
	if not debug_draw:
		return
	# Body-frame outline + foot anchor cross.
	var sz: Vector2 = _to_v2(_rig_data.get("size", [128, 160]))
	var rig_anchor: Vector2 = _to_v2(_rig_data.get("anchor", [64, 152]))
	var body_top: Vector2 = -rig_anchor
	draw_rect(Rect2(body_top, sz), Color(1, 1, 0, 0.3), false, 1.0)
	# Foot cross at (0,0) since rig_anchor IS the local origin.
	draw_line(Vector2(-6, 0), Vector2(6, 0), Color.RED, 1.0)
	draw_line(Vector2(0, -6), Vector2(0, 6), Color.RED, 1.0)
	# Bone pivots in green.
	for bone_name in _bones.keys():
		var node: Node2D = _bones[bone_name]
		var p: Vector2 = node.global_position - global_position
		draw_circle(p, 2.0, Color.GREEN)
