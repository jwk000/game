extends RefCounted
class_name BattleHudTopBar

##
## BattleHudTopBar — pure-function helpers driving the battle HUD top bar.
##
## v0.0.11 T120-B: when we extended the top-bar to show kill counts + battle
## duration, the formatting logic ("how do you turn 65000 ms into '01:05'?",
## "what does the kill display look like when both sides are still at 0/0?")
## got pulled out into this RefCounted helper so it can be unit-tested
## without booting a full SceneTree.
##
## BattleScene composes this helper at runtime — it does NOT replace any
## scene node; the existing HUD/TopBar/HBox + Label children stay where they
## are, and battle_scene.gd just calls into BattleHudTopBar.* to compute the
## display strings each tick.
##
## Why RefCounted with class_name (not autoload, not @tool):
##   - Free instances (no engine boot cost in tests).
##   - class_name lets test_battle_hud_top_bar.gd call the static methods
##     directly: BattleHudTopBar.format_duration_mmss(...).
##   - All methods are intentionally `static` so callers don't need to keep
##     an instance around; the class is just a namespace for these helpers.
##
## Reference: docs/10-development-plan/task-backlog.md T120 / T120-B.

## Format an elapsed-seconds float into an "MM:SS" wall-clock string.
##
## Always pads to 2 digits each side; floors fractional seconds (so a battle
## that ends at t=4.97s still reads "00:04" — same convention WC3 uses on
## its score-screen timer, which felt right in playtests).
##
## Edge cases:
##   - negatives (shouldn't happen but guarded) → "00:00"
##   - very long battles (> 60 min) → keep counting, e.g. "73:21". We don't
##     promote to HH:MM:SS because no test-battle should ever exceed an
##     hour, and if it does the player wants to see "this is taking
##     forever" front-and-center.
static func format_duration_mmss(seconds: float) -> String:
	if seconds <= 0.0 or is_nan(seconds) or is_inf(seconds):
		return "00:00"
	var total: int = int(floor(seconds))
	var mm: int = total / 60
	var ss: int = total % 60
	return "%02d:%02d" % [mm, ss]


## Build the kill-counter display text. Friendly kills appear in front of
## the separator, enemy kills behind. We deliberately do NOT show "0/0"
## or hide the widget at zero — a non-disappearing zero counter helps
## players notice the moment it ticks up to 1.
##
## Format: "⚔ <friendly_kills> : <enemy_kills>"
##   - friendly_kills = enemies the player has killed (i.e. _friendly_kills)
##   - enemy_kills    = friendlies the enemy has killed (i.e. _friendly_deaths)
##
## The crossed-swords glyph (U+2694) is supported by every default Godot
## DynamicFont fallback — same family as the 🟦/🟥 squares already used by
## FriendlyCount / EnemyCount, so the bar renders consistently on Honor 80.
static func build_kill_text(friendly_kills: int, enemy_kills: int) -> String:
	var fk: int = max(0, friendly_kills)
	var ek: int = max(0, enemy_kills)
	return "⚔ %d : %d" % [fk, ek]


## v0.0.13 T120-D — speed indicator text + color.
##
## SpeedLabel sits between DurationLabel and EnemyCount in the top bar,
## giving the player a persistent reminder of the current battle-speed
## multiplier (or pause state). SpeedPanel down at the bottom is the
## *control*; this label is the *status read-out* — together they form
## the same control/status duality the Allied vs Enemy counts already
## have on the bar.
##
## Format:
##   pause      → "⏸"            (single glyph, no number)
##   0.5× / 1×  → "⏱ 0.5×" / "⏱ 1×"
##   2× / 4×    → "⏱ 2×" / "⏱ 4×"
##
## "⏱" (U+23F1 STOPWATCH) and "⏸" (U+23F8 DOUBLE VERTICAL BAR) are both
## supported by Godot's default DynamicFont fallback chain — same family
## as ⚔ / 🟦 / 🟥 already on the bar. We render the multiplier with no
## space between number and "×" because "1×" reads as one token; the
## space between glyph and number is intentional ("⏱ 1×" not "⏱1×")
## so the icon reads as a separate label, mirroring the "⚔ N : M" kill
## counter convention.
##
## We treat pause as a *display override* — even if speed is set to 4×,
## a paused battle reads "⏸" because that's what the player needs to
## know first. Resuming restores whatever speed was queued, and the
## label flips back to "⏱ 4×" automatically because BattleScene re-
## binds on the EventBus.battle_resumed signal.
static func build_speed_text(speed: float, is_paused: bool) -> String:
	if is_paused:
		return "⏸"
	# Snap to the same allowed tier set TimeManager uses so a stray
	# 1.7× from somewhere weird still renders as a known tier rather
	# than "⏱ 1.7×". The classifier below shares this convention.
	var tier: float = _snap_speed_tier(speed)
	# Render integer tiers as "1×" / "2×" / "4×"; only 0.5× needs a
	# decimal. The is_equal_approx guard avoids "1.0×" leaking through
	# when speed is exactly 1.0.
	if is_equal_approx(tier, 0.5):
		return "⏱ 0.5×"
	return "⏱ %d×" % int(round(tier))


## Classify the SpeedLabel font color based on the current speed/pause
## state. We use 4 buckets:
##   paused    → muted gray  (low-contrast: "the world is on hold")
##   0.5×      → cool teal   (slow-mo, contemplative)
##   1× / 2×   → warm purple (default reading; matches "in the flow")
##   4×        → alert orange (high-contrast: "you are flying — do you mean to?")
##
## The 4× alert is the whole reason this label exists — players in
## v0.0.11 playtests forgot they had cranked the SpeedPanel up to 4×
## and would later wonder why a fight ended in 2 seconds. A persistent,
## color-coded indicator on the top bar makes that state inescapable.
static func classify_speed_color(speed: float, is_paused: bool) -> Color:
	if is_paused:
		return Color(0.60, 0.63, 0.66, 1.0)        # muted gray
	var tier: float = _snap_speed_tier(speed)
	if is_equal_approx(tier, 0.5):
		return Color(0.60, 0.85, 0.90, 1.0)        # cool teal
	if is_equal_approx(tier, 4.0):
		return Color(1.00, 0.70, 0.28, 1.0)        # alert orange
	# 1× / 2× share the resting purple — these are the "normal" tiers
	# the player spends most of the battle in.
	return Color(0.78, 0.66, 0.90, 1.0)            # warm purple


## Snap an arbitrary multiplier onto the closest allowed speed tier.
## Mirrors TimeManager._snap_to_index logic but operates on raw floats
## so it stays decoupled from the autoload (tests don't need TimeManager).
static func _snap_speed_tier(speed: float) -> float:
	const ALLOWED: Array[float] = [0.5, 1.0, 2.0, 4.0]
	if is_nan(speed) or is_inf(speed) or speed <= 0.0:
		return 1.0  # safe default; never produce "0×" / negative tiers
	var best: float = ALLOWED[0]
	var best_diff: float = absf(speed - ALLOWED[0])
	for i in range(1, ALLOWED.size()):
		var d: float = absf(speed - ALLOWED[i])
		if d < best_diff:
			best = ALLOWED[i]
			best_diff = d
	return best


## Compute the next elapsed-time accumulator value given the previous
## value, the per-frame delta, and whether the battle clock is currently
## frozen (paused / battle ended). Centralised here so tests can verify
## the freeze semantics without needing TimeManager + a SceneTree.
##
## Rules:
##   - frozen=true       → return previous (no time passes)
##   - delta < 0         → return previous (defensive; engine never gives
##                          negative delta but a test fixture might)
##   - active speed mul  → IGNORED (we want wall-clock perceived seconds,
##                          so 4× battle still ticks at 1 s per real second)
##   - normal case       → previous + delta
##
## Returning a fresh float instead of mutating an out-param keeps the
## helper pure-functional, which is what makes the unit-test ergonomics
## nice (single equality assertion per case).
static func tick_elapsed(prev_seconds: float, delta: float, frozen: bool) -> float:
	if frozen:
		return prev_seconds
	if delta < 0.0 or is_nan(delta) or is_inf(delta):
		return prev_seconds
	return prev_seconds + delta
