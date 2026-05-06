extends RefCounted
class_name UnitSpriteLoader
##
## UnitSpriteLoader — Build a Godot SpriteFrames at runtime by scanning
## `art/units/{race}/{unit_id}_*.png` for the standard 10-frame layout:
##
##   {unit_id}_idle.png         → 1 frame, "idle" anim, looped, 4 fps
##   {unit_id}_walk_0..3.png    → 4 frames, "walk" anim, looped, 8 fps
##   {unit_id}_attack_0..3.png  → 4 frames, "attack" anim, ONE-SHOT, 12 fps
##   {unit_id}_death.png        → 1 frame, "death" anim, ONE-SHOT, 4 fps
##
## v0.0.4 / T113: Replaces UnitBase ColorRect placeholders with real sprites.
##
## Design notes
## ────────────
## - **Process-wide cache** (`_cache: Dictionary[StringName, SpriteFrames]`)
##   so each unit type loads PNGs exactly once even if 50 instances spawn.
## - **Graceful degradation**: missing optional frames (e.g. no death image)
##   collapse the related anim to whatever frames exist; missing idle.png
##   logs an error and returns null (caller's responsibility to fall back
##   to the ColorRect placeholder path in UnitBase).
## - **Pure RefCounted** with only `static` API → trivially mockable in tests
##   and safe to call from `_ready()` (no node tree dependency).
## - Race name comes from `GameEnums.Race.keys()[r].to_lower()` so adding
##   ORC / UNDEAD races later is a zero-code change — just drop PNGs in
##   `art/units/orc/` and the loader picks them up.
##
## Reference: docs/03-units-races/README.md §3.4 sprite production pipeline
##            (10 frames per unit, manual SpriteFrames build deferred to v0.0.4)

# ─── Constants ───────────────────────────────────────────────────────────────

## Where unit PNGs live, relative to res://. Sub-folder = lowercase race name.
const ART_ROOT: String = "res://art/units"

## How many walk-cycle frames to expect per unit.
const WALK_FRAMES: int = 4
## How many attack-cycle frames to expect per unit.
const ATTACK_FRAMES: int = 4

## Default playback speeds (fps). Tuned for 1x TimeManager scale.
## - idle: gentle breathing
## - walk: footstep cadence at move_speed=270
## - attack: snappy swing, syncs with attack_interval=1.0–1.5s
## - death: linger on first frame before fade (UnitBase tween still controls fadeout)
const FPS_IDLE: float = 4.0
const FPS_WALK: float = 8.0
const FPS_ATTACK: float = 12.0
const FPS_DEATH: float = 4.0

# ─── Cache ───────────────────────────────────────────────────────────────────

## Process-wide cache. Key = `unit_id` (StringName), value = SpriteFrames.
## `null` cache entry means we already tried and failed → don't re-attempt.
static var _cache: Dictionary = {}


# ─── Public API ──────────────────────────────────────────────────────────────

## Get (or build) a SpriteFrames for the given unit. Returns null if no
## idle.png is found (caller should fall back to placeholder visuals).
##
## Side effect: caches the result so subsequent calls are O(1).
##
## @param unit_id   StringName like &"h1_squire" — must match PNG filename prefix
## @param race      GameEnums.Race — picks the sub-folder under art/units/
## @return          SpriteFrames or null
static func get_sprite_frames(unit_id: StringName, race: int) -> SpriteFrames:
	if unit_id == &"":
		# Soft warning rather than push_error: callers (UnitBase) recover by
		# falling back to ColorRect placeholder visuals; an error would spam
		# logs in headless smoke tests using FakeUnit fixtures.
		push_warning("[UnitSpriteLoader] unit_id is empty")
		return null

	# Cache hit (including negative-cache: explicitly stored null).
	if _cache.has(unit_id):
		return _cache[unit_id]

	var race_dir: String = _race_folder_name(race)
	if race_dir == "":
		# Warning, not error — see push_warning rationale above.
		push_warning("[UnitSpriteLoader] No art folder for race index %d (unit %s); will use placeholder" % [race, unit_id])
		_cache[unit_id] = null
		return null

	var frames: SpriteFrames = _build_frames(unit_id, race_dir)
	# Always cache (including null) to avoid retry storms in _physics_process.
	_cache[unit_id] = frames
	return frames


## Test/dev helper: clear cache so reloading PNGs in editor takes effect.
static func clear_cache() -> void:
	_cache.clear()


## Test helper: how many cached entries (positive + negative)?
static func cache_size() -> int:
	return _cache.size()


# ─── Internals ───────────────────────────────────────────────────────────────

static func _race_folder_name(race: int) -> String:
	# GameEnums.Race.keys() = ["NEUTRAL", "HUMAN", "ORC", "UNDEAD"].
	# Folder convention: lowercase. NEUTRAL has no PNGs in v0.0.4 so reject early.
	var keys: Array = GameEnums.Race.keys()
	if race < 0 or race >= keys.size():
		return ""
	var name: String = String(keys[race]).to_lower()
	if name == "neutral":
		return ""
	return name


## Build the SpriteFrames by loading each expected PNG. Missing files are
## skipped with a warning (except idle.png — without it, return null).
static func _build_frames(unit_id: StringName, race_dir: String) -> SpriteFrames:
	var base: String = "%s/%s/%s" % [ART_ROOT, race_dir, String(unit_id)]

	var idle_tex: Texture2D = _try_load_texture("%s_idle.png" % base)
	if idle_tex == null:
		# No idle frame = no sprites for this unit. Caller falls back.
		# Don't push_error here; some units may legitimately not have art yet
		# (e.g. orc race during human-only MVP). Log at info level.
		print("[UnitSpriteLoader] No idle sprite for %s at %s_idle.png — using placeholder" % [unit_id, base])
		return null

	var sf: SpriteFrames = SpriteFrames.new()

	# ─── idle (always 1 frame, looped) ───
	sf.add_animation(&"idle")
	sf.set_animation_loop(&"idle", true)
	sf.set_animation_speed(&"idle", FPS_IDLE)
	sf.add_frame(&"idle", idle_tex)

	# ─── walk (0..N frames, looped). Falls back to idle if no walk frames. ───
	sf.add_animation(&"walk")
	sf.set_animation_loop(&"walk", true)
	sf.set_animation_speed(&"walk", FPS_WALK)
	var walk_added: int = 0
	for i in WALK_FRAMES:
		var t: Texture2D = _try_load_texture("%s_walk_%d.png" % [base, i])
		if t != null:
			sf.add_frame(&"walk", t)
			walk_added += 1
	if walk_added == 0:
		sf.add_frame(&"walk", idle_tex)  # Walk-as-idle fallback.

	# ─── attack (0..N frames, ONE-SHOT). Falls back to idle. ───
	sf.add_animation(&"attack")
	sf.set_animation_loop(&"attack", false)
	sf.set_animation_speed(&"attack", FPS_ATTACK)
	var atk_added: int = 0
	for i in ATTACK_FRAMES:
		var t: Texture2D = _try_load_texture("%s_attack_%d.png" % [base, i])
		if t != null:
			sf.add_frame(&"attack", t)
			atk_added += 1
	if atk_added == 0:
		sf.add_frame(&"attack", idle_tex)

	# ─── death (1 frame, ONE-SHOT). Falls back to idle. ───
	sf.add_animation(&"death")
	sf.set_animation_loop(&"death", false)
	sf.set_animation_speed(&"death", FPS_DEATH)
	var death_tex: Texture2D = _try_load_texture("%s_death.png" % base)
	if death_tex != null:
		sf.add_frame(&"death", death_tex)
	else:
		sf.add_frame(&"death", idle_tex)

	return sf


## Wrapper around ResourceLoader.load() that returns null instead of pushing
## errors when the file genuinely doesn't exist (so missing optional frames
## don't spam the log on every spawn).
static func _try_load_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path, "Texture2D"):
		return null
	var res: Resource = ResourceLoader.load(path, "Texture2D")
	if res is Texture2D:
		return res
	return null
