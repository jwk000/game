extends Node2D
class_name FloatingDamageLabel
##
## FloatingDamageLabel — short-lived floating damage number that pops up
## above a unit when they take damage (v0.0.17 T120-F).
##
## Lifecycle:
##   1. BattleScene._on_any_unit_damaged spawns one of these on the
##      victim's world position, calls setup(amount, is_crit).
##   2. _ready starts a Tween: Y -50 + alpha 1→0 over 0.6s.
##   3. Tween's finished signal queue_free's this node.
##
## Why Node2D + Label child (not just a Label):
##   - We need world-space placement (above a unit's head). Control
##     nodes layout in viewport pixels which complicates that.
##   - Adding a Label as a child of a Node2D works in Godot 4 — Control
##     children render into their Node2D parent's transform.
##
## Why a separate class instead of inline-built in BattleScene:
##   - 30+ damage events per fight need queue_free + Tween bookkeeping
##     each. Bundling into a self-contained scene-script keeps
##     BattleScene cleaner (it only spawns, doesn't manage lifetime).
##   - Unit-testable: tests can construct one, call setup, snapshot
##     visible properties without booting BattleScene.
##
## ─── Tunables ────────────────────────────────────────────────────────

const FLOAT_DURATION_S: float = 0.6
const FLOAT_DISTANCE_PX: float = 50.0

## v0.0.18 T120-G — spawn-time horizontal/vertical jitter so a unit
## taking multiple hits in a 0.6s window doesn't stack labels on a
## single vertical line. A small horizontal spread (±15px) reads as
## "popcorn scatter" without losing the "above this unit" anchor;
## negative-only Y jitter (0..-10px) means stacked labels still
## start at or above head height, never below.
const JITTER_HORIZONTAL_PX: float = 15.0
const JITTER_VERTICAL_MAX_PX: float = 10.0
## Damage amount thresholds → which font_size + color tier applies.
## Tuned against the v0.0.3 unit kit:
##   - normal hits land 20-30 (e.g. squire on knight)
##   - splash hits land 100-150 (catapult)
## So 'big' kicks in around 80 for catapult / sorceress crits, and
## 'major' is reserved for the heaviest swings.
const TIER_NORMAL_MAX: int = 29
const TIER_BIG_MAX: int = 79

## v0.0.13 SpeedLabel established a color language already (warm gold
## for victory, cold blue for defeat). Damage tier colors deliberately
## sidestep both — neutral white / mid-saturation orange / bright red
## form their own readable scale that doesn't conflict.
const COLOR_NORMAL: Color = Color(0.95, 0.95, 0.95)            # near-white
const COLOR_BIG: Color = Color(1.00, 0.70, 0.20)               # warm orange
const COLOR_MAJOR: Color = Color(1.00, 0.20, 0.20)             # alarm red
const FONT_SIZE_NORMAL: int = 22
const FONT_SIZE_BIG: int = 28
const FONT_SIZE_MAJOR: int = 36

## ─── State ───────────────────────────────────────────────────────────
var _label: Label = null
var _tween: Tween = null


func _ready() -> void:
	# Label was added in setup() if called early, or we need to add a
	# placeholder so geometry helpers work even pre-setup.
	if _label == null:
		_build_label()
	_start_float_tween()


## Configure this label's text + color tier. Call BEFORE adding to
## tree (so _ready picks up the values), or call after add_child and
## the values will apply on the next frame anyway since _label is
## member-stored.
func setup(amount: int, _is_crit_unused: bool = false) -> void:
	# is_crit is reserved for future critical-hit styling but currently
	# unused — color tier is derived from amount alone. Kept on the API
	# so callers can plumb the flag through without an interface break
	# when crits land.
	if _label == null:
		_build_label()
	var text: String = "-%d" % max(0, amount)
	_label.text = text
	var tier: int = classify_tier(amount)
	var color: Color = _color_for_tier(tier)
	var font_size: int = _font_size_for_tier(tier)
	_label.add_theme_color_override("font_color", color)
	_label.add_theme_font_size_override("font_size", font_size)
	# Re-center the label horizontally on the parent's origin. Defer
	# one frame because Label.size only resolves after layout runs;
	# a fresh Label.size is (0,0) before its first _ready.
	call_deferred("_recenter_label")


## Pure helper: classify a raw damage amount into one of three tiers.
## Exposed static so unit tests can lock the threshold table without
## having to instantiate the node.
##   0 = normal (small chip damage)
##   1 = big    (mid hit, color shift)
##   2 = major  (heavy / splash / crit)
static func classify_tier(amount: int) -> int:
	if amount <= TIER_NORMAL_MAX:
		return 0
	if amount <= TIER_BIG_MAX:
		return 1
	return 2


## v0.0.18 T120-G — spawn jitter offset generator. Caller passes its
## own RandomNumberGenerator so tests can seed deterministic output;
## production callers pass null and we fall through to the global
## RNG (cheap, non-deterministic, fine for visual noise).
##
## Returns a Vector2 offset to ADD to the unit-head spawn anchor.
## Range:
##   x: [-JITTER_HORIZONTAL_PX, +JITTER_HORIZONTAL_PX]   (±15px)
##   y: [-JITTER_VERTICAL_MAX_PX, 0]                     (-10..0px)
##
## We bias Y to negative-only so consecutive hits' labels start at or
## above the previous one — they never appear below the HP bar where
## they'd compete with the bar fill animation for attention.
static func compute_spawn_jitter(rng: RandomNumberGenerator = null) -> Vector2:
	var x: float
	var y: float
	if rng != null:
		x = rng.randf_range(-JITTER_HORIZONTAL_PX, JITTER_HORIZONTAL_PX)
		y = rng.randf_range(-JITTER_VERTICAL_MAX_PX, 0.0)
	else:
		x = randf_range(-JITTER_HORIZONTAL_PX, JITTER_HORIZONTAL_PX)
		y = randf_range(-JITTER_VERTICAL_MAX_PX, 0.0)
	return Vector2(x, y)


func _color_for_tier(tier: int) -> Color:
	match tier:
		0: return COLOR_NORMAL
		1: return COLOR_BIG
		2: return COLOR_MAJOR
		_: return COLOR_NORMAL


func _font_size_for_tier(tier: int) -> int:
	match tier:
		0: return FONT_SIZE_NORMAL
		1: return FONT_SIZE_BIG
		2: return FONT_SIZE_MAJOR
		_: return FONT_SIZE_NORMAL


func _build_label() -> void:
	_label = Label.new()
	_label.name = "Text"
	_label.text = "0"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_color", COLOR_NORMAL)
	_label.add_theme_font_size_override("font_size", FONT_SIZE_NORMAL)
	# Outline for legibility against busy battlefield backdrops.
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)


func _recenter_label() -> void:
	if _label == null or not is_instance_valid(_label):
		return
	# Anchor center-bottom of the label on this Node2D's origin so
	# the float tween moves the text upward from the unit's head.
	var s: Vector2 = _label.size
	_label.position = Vector2(-s.x * 0.5, -s.y)


func _start_float_tween() -> void:
	# Set initial visual state explicitly so re-using a freed instance
	# (shouldn't happen but defense-in-depth) doesn't carry over half-
	# faded modulate.
	modulate = Color(1, 1, 1, 1)
	_tween = create_tween().set_parallel(true)
	# Two parallel tracks: alpha + Y position. Both ease out so the
	# label slows as it ascends, mirroring the natural arc players
	# expect from "popcorn" damage numbers.
	_tween.tween_property(self, "modulate:a", 0.0, FLOAT_DURATION_S) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(
		self, "position:y", position.y - FLOAT_DISTANCE_PX, FLOAT_DURATION_S
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# Self-free when both tracks finish — keeps BattleScene from having
	# to track active labels.
	_tween.finished.connect(queue_free)


# ─── Test inspectors (v0.0.17 T120-F) ────────────────────────────────


## Returns a snapshot of what this label currently displays. Tests
## use this to assert outputs without scraping the Label node.
func get_display() -> Dictionary:
	var out: Dictionary = {
		"text": "",
		"font_color": COLOR_NORMAL,
		"font_size": FONT_SIZE_NORMAL,
		"alpha": modulate.a,
	}
	if _label != null and is_instance_valid(_label):
		out["text"] = _label.text
		if _label.has_theme_color_override("font_color"):
			out["font_color"] = _label.get_theme_color("font_color")
		if _label.has_theme_font_size_override("font_size"):
			out["font_size"] = _label.get_theme_font_size("font_size")
	return out
