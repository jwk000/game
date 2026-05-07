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
