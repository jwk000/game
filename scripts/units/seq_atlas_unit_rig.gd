extends Node2D
class_name SeqAtlasUnitRig
##
## v0.0.8.1 — Sequence-frame atlas renderer + animation state machine.
##
## See docs/03-units-races/units-sequence-atlas-spec.md for the full
## design contract. The short version:
##
##   - Loads art/units_seq/<race>/<unit_id>/atlas.json (schema v2).
##   - Plays one of 5 animations: idle / walk / attack / hit / die.
##   - `hit` is SYNTHETIC: while in hit state we display the unit's
##     idle frame 0 and rely on UnitBase._play_hit_flash() for the
##     visual punch. No AI-authored hit frames.
##   - Has an explicit STATE MACHINE with these transition rules
##     (see _request_action below):
##
##       IDLE/WALK    ⇄ instant (no need to wait for end-of-cycle)
##       ATTACK/HIT   = one-shot, must finish; mid-shot requests are queued
##       DIE          = sink state, never exits, always preempts
##
##   - When `hit` finishes, the state machine returns to whatever was
##     active before hit fired (so "hit while walking" returns to walk
##     rather than freezing on idle).
##
## Public API (intentionally close to AnimatedSprite2D so UnitBase swaps
## freely with the SkeletalUnitRig fallback):
##
##   .play(action_name: StringName)        # request an action; honours state machine
##   .stop()                               # pause playback (debug)
##   .is_playing() -> bool
##   .get_current_action() -> StringName   # the *active* state, not what's queued
##   .set_facing_vec(facing: Vector2)      # picks dir + flip_h
##   .set_facing_left(left: bool)
##
##   signal animation_finished(action_name)
##   signal state_entered(state)
##   signal state_exited(state)
##   signal hit_frame(action_name)         # attack frame 3 — for delayed-damage hookups

# ─── Configuration ──────────────────────────────────────────────────────────

@export_file("*.json") var atlas_json_path: String = ""
@export var auto_play_idle: bool = true
@export var debug_draw: bool = false


# ─── Atlas data (loaded from atlas.json) ────────────────────────────────────

var _atlas_data: Dictionary = {}
var _atlas_texture: Texture2D = null

var _frames: Dictionary = {}          # frame_id -> Rect2 (region in atlas)
var _animations: Dictionary = {}      # action -> {loop, fps, synthetic, frames, ...}
var _cell_w: float = 128.0
var _cell_h: float = 128.0
var _foot_norm: Vector2 = Vector2(0.5, 0.86)
var _target_height: float = 128.0
var _fps_default: float = 10.0


# ─── Sprite + facing ────────────────────────────────────────────────────────

var _sprite: Sprite2D = null
var _current_dir: String = "se"
var _flip_h: bool = false
var _facing_deg: float = 30.0     # 0=right, +90=down


# ─── State machine ──────────────────────────────────────────────────────────
#
# We keep three pieces of state:
#   _state         the action currently being shown on screen
#   _prev_state    the state we were in before entering hit (so hit can
#                  bounce back to the right idle/walk after)
#   _queued_action a single-slot "next action to play after the current
#                  one-shot finishes" — overwritten if multiple requests
#                  arrive during a one-shot
#
# IDLE and WALK are interruptible (their first-frame poses are visually
# close to a neutral standing pose, so an instant cut is fine). ATTACK
# and HIT are not — they finish and then drain the queue.

const STATE_IDLE   := &"idle"
const STATE_WALK   := &"walk"
const STATE_ATTACK := &"attack"
const STATE_HIT    := &"hit"
const STATE_DIE    := &"die"

# Which states are interruptible by an "instant" request (idle/walk).
# Note: hit cannot be requested *into* itself with restart — repeated hits
# extend the existing hit timer instead (see _request_action HIT branch).
const _INTERRUPTIBLE_STATES := [STATE_IDLE, STATE_WALK]
# Which states are one-shot — they must reach end_of_clip before any other
# transition (except DIE, which always preempts).
const _ONESHOT_STATES := [STATE_ATTACK, STATE_HIT, STATE_DIE]

var _state: StringName = STATE_IDLE
var _prev_state: StringName = STATE_IDLE
var _queued_action: StringName = &""


# ─── Playback state ─────────────────────────────────────────────────────────

var _frame_idx: int = 0
var _frame_time: float = 0.0          # accumulated time within current frame
var _is_playing: bool = false
var _last_hit_emit_frame: int = -1

# Synthetic-hit specifics: how long we stay in hit state before auto-exit
var _hit_elapsed: float = 0.0
var _hit_duration: float = 0.5


signal animation_finished(action_name: StringName)
signal state_entered(state: StringName)
signal state_exited(state: StringName)
signal hit_frame(action_name: StringName)


# ─── Lifecycle ──────────────────────────────────────────────────────────────

func _ready() -> void:
	if atlas_json_path != "":
		load_atlas(atlas_json_path)
	if auto_play_idle and _animations.has(String(STATE_IDLE)):
		play(STATE_IDLE)


func _process(delta: float) -> void:
	if not _is_playing:
		return
	if _state == STATE_HIT and _is_synthetic(_state):
		_tick_hit(delta)
		return
	if _animations.is_empty():
		return
	_tick_atlas_frame(delta)


# ─── Public API ─────────────────────────────────────────────────────────────

## Load (or reload) an atlas. Rebuilds the sprite from scratch.
func load_atlas(path: String) -> void:
	if _sprite != null and is_instance_valid(_sprite):
		_sprite.queue_free()
	_sprite = null
	_atlas_data.clear()
	_atlas_texture = null
	_frames.clear()
	_animations.clear()
	_state = STATE_IDLE
	_prev_state = STATE_IDLE
	_queued_action = &""
	_is_playing = false

	var dict: Dictionary = _load_json(path)
	if dict.is_empty():
		return
	_atlas_data = dict

	var atlas_meta: Dictionary = dict.get("atlas", {})
	var image_name: String = String(atlas_meta.get("image", "atlas.png"))
	var atlas_dir := path.get_base_dir()
	var image_path := atlas_dir + "/" + image_name
	if not ResourceLoader.exists(image_path):
		push_error("[SeqAtlasUnitRig] atlas image missing: %s" % image_path)
		return
	_atlas_texture = load(image_path) as Texture2D
	if _atlas_texture == null:
		push_error("[SeqAtlasUnitRig] failed to load atlas texture: %s"
			% image_path)
		return

	var cell: Array = atlas_meta.get("cell", [128, 128])
	if cell.size() >= 2:
		_cell_w = float(cell[0])
		_cell_h = float(cell[1])

	var anchor: Dictionary = dict.get("anchor", {})
	var foot: Variant = anchor.get("foot_norm", [0.5, 0.86])
	if foot is Array and foot.size() >= 2:
		_foot_norm = Vector2(float(foot[0]), float(foot[1]))
	_target_height = float(anchor.get("target_height", _cell_h))
	_fps_default = float(dict.get("fps_default", 10.0))

	# Frame rect lookup
	var frames_dict: Dictionary = dict.get("frames", {})
	for key in frames_dict.keys():
		var fr: Dictionary = frames_dict[key]
		var rect_arr: Variant = fr.get("rect", null)
		if rect_arr is Array and rect_arr.size() >= 4:
			_frames[key] = Rect2(
				float(rect_arr[0]), float(rect_arr[1]),
				float(rect_arr[2]), float(rect_arr[3]))

	# Animations dict (kept by reference)
	_animations = dict.get("animations", {})

	# Build the sprite
	_sprite = Sprite2D.new()
	_sprite.centered = false
	var atlas_tex := AtlasTexture.new()
	atlas_tex.atlas = _atlas_texture
	atlas_tex.region = Rect2(0, 0, _cell_w, _cell_h)
	_sprite.texture = atlas_tex
	_sprite.position = Vector2(-_cell_w * 0.5, -_foot_norm.y * _cell_h)
	add_child(_sprite)

	_recompute_dir_and_flip()


## Public play() — entry point for *external* requests. Goes through the
## state machine.
func play(action_name: StringName) -> void:
	_request_action(action_name)


## Pause playback. Used by the preview tool's space-bar handler. Doesn't
## change state — just freezes time.
func stop() -> void:
	_is_playing = false


func is_playing() -> bool:
	return _is_playing


func get_current_action() -> StringName:
	return _state


## Backwards-compat shim — older callers used `get_current_animation`
## (matching AnimatedSprite2D's API).
func get_current_animation() -> StringName:
	return _state


## Set facing using a 2D vector. Picks the nearest stored direction
## (se/ne) and sets flip_h for the SW/NW mirror.
func set_facing_vec(facing: Vector2) -> void:
	if facing.length_squared() < 1e-6:
		return
	_facing_deg = rad_to_deg(facing.angle())
	_recompute_dir_and_flip()


func set_facing_left(left: bool) -> void:
	if _flip_h == left:
		return
	_flip_h = left
	_apply_flip()


# ─── State machine ──────────────────────────────────────────────────────────

# Decision logic for what happens when an external play(action_name) lands.
# This is the single chokepoint where the rules in spec §5 live.
func _request_action(action_name: StringName) -> void:
	if not _animations.has(String(action_name)):
		# Fall through to idle if requested action is missing; don't bail.
		if _animations.has(String(STATE_IDLE)):
			action_name = STATE_IDLE
		else:
			push_warning("[SeqAtlasUnitRig] unknown action '%s' (no idle "
				+ "fallback either)" % action_name)
			return

	# 1. Die is a sink state: nothing transitions out.
	if _state == STATE_DIE:
		return

	# 2. Die preempts everything immediately.
	if action_name == STATE_DIE:
		_enter_state(STATE_DIE)
		return

	# 3. Repeated hit while already in hit: just reset/extend the timer
	#    so chained hits show the white flash again without making the
	#    state machine bounce.
	if _state == STATE_HIT and action_name == STATE_HIT:
		_hit_elapsed = 0.0
		_last_hit_emit_frame = -1
		return

	# 4. If the current state is one-shot AND the request isn't die,
	#    we either re-fire (same action) or queue (different action).
	if _state in _ONESHOT_STATES:
		if _state == action_name and _state == STATE_ATTACK:
			# Re-fire attack from frame 0 — common pattern for fast
			# attack-interval units that re-attack mid-recovery.
			_enter_state(STATE_ATTACK)
			return
		# Otherwise queue. Single-slot queue: latest request wins.
		_queued_action = action_name
		return

	# 5. We're in idle/walk and someone requested a state. All transitions
	#    are allowed instantly because both states' first-frame poses are
	#    visually close to a neutral stance — instant cut looks fine.
	_enter_state(action_name)


# Actually transition into a state. Drains any prep work (frame counter
# reset, prev-state snapshot for hit, signal emission) and starts playback.
func _enter_state(new_state: StringName) -> void:
	if _state != new_state:
		state_exited.emit(_state)

	# Snapshot prev state when entering hit (so hit-finished bounces back
	# to walk if we were walking when struck, idle otherwise). Don't
	# snapshot when re-entering hit; keep the original prev.
	if new_state == STATE_HIT and _state != STATE_HIT:
		_prev_state = _state if _state in _INTERRUPTIBLE_STATES else STATE_IDLE
	# Snapshot prev for non-hit too — it's used by the queue drain below
	# and lets hit-finished select a sensible bounce-back.
	elif new_state != STATE_HIT and new_state in _INTERRUPTIBLE_STATES:
		_prev_state = new_state

	_state = new_state
	_frame_idx = 0
	_frame_time = 0.0
	_last_hit_emit_frame = -1
	_hit_elapsed = 0.0
	_queued_action = &""    # clear queue on every state entry — fresh start
	_is_playing = true

	# Synthetic-state setup (hit reads idle frame 0)
	if _is_synthetic(new_state):
		var anim: Dictionary = _animations.get(String(new_state), {})
		_hit_duration = float(anim.get("duration", 0.5))
		_apply_synthetic_frame()
	else:
		_apply_frame()

	state_entered.emit(new_state)


# What happens when a one-shot animation reaches its last frame.
func _on_action_finished() -> void:
	animation_finished.emit(_state)
	# 1. Die: stay on last frame, stop playing, never advance.
	if _state == STATE_DIE:
		_is_playing = false
		return
	# 2. Hit: auto-bounce to prev_state.
	if _state == STATE_HIT:
		_enter_state(_prev_state)
		return
	# 3. Attack (or any other future one-shot): drain queue if any,
	#    else fall back to prev_state (idle by default).
	if _queued_action != &"":
		var next: StringName = _queued_action
		_queued_action = &""
		_enter_state(next)
		return
	_enter_state(_prev_state)


# ─── Playback tick (atlas-frame path) ───────────────────────────────────────

func _tick_atlas_frame(delta: float) -> void:
	var anim: Dictionary = _animations.get(String(_state), {})
	if anim.is_empty() or bool(anim.get("synthetic", false)):
		return
	var fps: float = float(anim.get("fps", _fps_default))
	if fps <= 0:
		fps = _fps_default
	var per_frame: float = 1.0 / fps
	_frame_time += delta
	while _frame_time >= per_frame:
		_frame_time -= per_frame
		_frame_idx += 1
		var frames_for_dir: Array = _frames_for_current()
		var n: int = frames_for_dir.size()
		if n == 0:
			_is_playing = false
			return
		# Emit hit_frame at attack's hit_frame (one-shot per attack).
		if _state == STATE_ATTACK:
			var hit_at: int = int(anim.get("hit_frame", -1))
			if hit_at >= 0 and _frame_idx == hit_at \
					and _last_hit_emit_frame != hit_at:
				_last_hit_emit_frame = hit_at
				hit_frame.emit(_state)
		if _frame_idx >= n:
			if bool(anim.get("loop", false)):
				_frame_idx = 0
				_last_hit_emit_frame = -1
			else:
				_frame_idx = n - 1
				_apply_frame()
				_on_action_finished()
				return
		_apply_frame()


# ─── Synthetic-hit tick ─────────────────────────────────────────────────────
#
# For hit we display idle frame 0 of the current direction (no per-frame
# advance) and tick a duration timer. UnitBase's _play_hit_flash() handles
# the white-punch visual independently — the rig only needs to control
# state and timing.
func _tick_hit(delta: float) -> void:
	_hit_elapsed += delta
	if _hit_elapsed >= _hit_duration:
		_on_action_finished()


func _apply_synthetic_frame() -> void:
	if _sprite == null:
		return
	# Show idle frame 0 of the current direction.
	var idle_anim: Dictionary = _animations.get(String(STATE_IDLE), {})
	var per_dir: Dictionary = idle_anim.get("frames", {})
	var arr: Array = per_dir.get(_current_dir, [])
	if arr.is_empty():
		return
	var fid: String = String(arr[0])
	var rect: Rect2 = _frames.get(fid, Rect2(0, 0, _cell_w, _cell_h))
	var atex: AtlasTexture = _sprite.texture as AtlasTexture
	if atex != null:
		atex.region = rect


func _is_synthetic(state: StringName) -> bool:
	var anim: Dictionary = _animations.get(String(state), {})
	return bool(anim.get("synthetic", false))


# ─── Direction selection (unchanged from v0.0.8) ────────────────────────────

func _recompute_dir_and_flip() -> void:
	var deg: float = fposmod(_facing_deg + 180.0, 360.0) - 180.0
	var south_half: bool = deg >= -22.5 and deg < 157.5
	var pick_dir: String
	var flip: bool
	if south_half:
		pick_dir = "se"
		flip = deg >= 112.5 or deg < -22.5
	else:
		pick_dir = "ne"
		flip = deg < -112.5 or deg >= 157.5
	if pick_dir != _current_dir or flip != _flip_h:
		_current_dir = pick_dir
		_flip_h = flip
		_apply_flip()
		# Refresh frame to use the new dir's frames
		if _state != &"":
			if _is_synthetic(_state):
				_apply_synthetic_frame()
			else:
				_apply_frame()


func _apply_flip() -> void:
	if _sprite == null:
		return
	if _flip_h:
		_sprite.scale.x = -1.0
		_sprite.position.x = _cell_w * 0.5
	else:
		_sprite.scale.x = 1.0
		_sprite.position.x = -_cell_w * 0.5


func _frames_for_current() -> Array:
	var anim: Dictionary = _animations.get(String(_state), {})
	if anim.is_empty():
		return []
	var per_dir: Dictionary = anim.get("frames", {})
	var arr: Variant = per_dir.get(_current_dir, [])
	if arr is Array:
		return arr
	return []


func _apply_frame() -> void:
	if _sprite == null:
		return
	var frames: Array = _frames_for_current()
	if frames.is_empty():
		return
	var idx: int = clamp(_frame_idx, 0, frames.size() - 1)
	var fid: String = String(frames[idx])
	var rect: Rect2 = _frames.get(fid, Rect2(0, 0, _cell_w, _cell_h))
	var atex: AtlasTexture = _sprite.texture as AtlasTexture
	if atex != null:
		atex.region = rect


# ─── Helpers ────────────────────────────────────────────────────────────────

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("[SeqAtlasUnitRig] file missing: %s" % path)
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("[SeqAtlasUnitRig] JSON parse failed: %s" % path)
		return {}
	return parsed


# ─── Debug draw ─────────────────────────────────────────────────────────────

func _draw() -> void:
	if not debug_draw:
		return
	draw_line(Vector2(-6, 0), Vector2(6, 0), Color.RED, 1.0)
	draw_line(Vector2(0, -6), Vector2(0, 6), Color.RED, 1.0)
	var top_left := Vector2(-_cell_w * 0.5, -_foot_norm.y * _cell_h)
	var sz := Vector2(_cell_w, _cell_h)
	draw_rect(Rect2(top_left, sz), Color(0.5, 0.5, 1.0, 0.5), false, 1.0)
