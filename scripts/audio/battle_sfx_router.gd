extends RefCounted
class_name BattleSfxRouter
##
## BattleSfxRouter — pure-function routing of EventBus signals to
## SFX resource paths (v0.0.20 T133).
##
## ─── Architecture ────────────────────────────────────────────────────
## Same pattern as BattleHudTopBar (v0.0.11) and BattleMvpScorer
## (v0.0.14): RefCounted with all-static helpers + class_name so unit
## tests can call the routing logic without booting SceneTree, and
## without instantiating an EventBus subscriber.
##
## The conductor that actually subscribes to EventBus and pumps
## results into AudioManager.play_sfx() lives in
## scripts/audio/battle_sfx_conductor.gd. Conductor's only job is
## "convert signal callbacks into route_*() calls + apply throttling
## + push the resulting path string to AudioManager"; this file owns
## the policy ("which event maps to which SFX, and what's the
## minimum interval between two of the same SFX").
##
## ─── Why route to STRING paths instead of preloading streams ────────
## - SFX assets are produced by a parallel session (audio/sfx/ + the
##   tools/audio pipeline). They'll arrive as files at predictable
##   paths but the timing is uncoordinated with this work. Returning
##   string paths means we can ship the routing logic + Conductor +
##   tests *before* the audio files exist, and AudioManager.play_sfx
##   silent-fails when ResourceLoader.exists(path) is false (line
##   120-122 of audio_manager.gd v1.0).
## - Tests assert "event X routes to the path string Y" without ever
##   needing real audio resources on disk.
## - When files arrive: zero code change needed — silent fail starts
##   producing actual sound.
##
## ─── SFX Path Convention ─────────────────────────────────────────────
## All paths under res://audio/sfx/, prefix `sfx_` to match the
## audio_manager.gd documented usage example
## (sfx_ui_001_click.wav).
##
## Two naming themes:
##   - Combat:   sfx_combat_<tier>.wav        (light/medium/heavy hit)
##               sfx_combat_unit_death.wav
##   - UI/Meta:  sfx_ui_<action>.wav          (pause/resume/speed_change)
##               sfx_battle_<outcome>.wav     (victory/defeat result panels)
##
## Returning empty string ("") means "this event should not produce
## sound" — let the conductor short-circuit before calling
## AudioManager. This keeps the no-op test path free of mock-AudioManager
## boilerplate.
##
## ─── Throttling ──────────────────────────────────────────────────────
## unit_damaged in a busy 8v8 mid-fight can fire 20+ times per second.
## Playing 20 hit sounds per second is an aggressive cymbal crash; we
## throttle each tier's SFX to a minimum 50ms gap between plays so
## the soundscape stays legible.
##
## Throttle state lives in the Conductor (one instance per battle), but
## the should_play() helper is static + takes the timestamp + last-
## play map as parameters so the policy is unit-testable as a pure
## function.

# ─── SFX Path Constants ──────────────────────────────────────────────
##
## Paths are exposed as constants so tests can lock the routing table
## ("event X routes to path Y") without scraping internals. If the
## audio sub-team ships files with different names, tweak these and
## the tests catch the migration in one spot.

const SFX_HIT_LIGHT: String = "res://audio/sfx/sfx_combat_hit_light.wav"
const SFX_HIT_MEDIUM: String = "res://audio/sfx/sfx_combat_hit_medium.wav"
const SFX_HIT_HEAVY: String = "res://audio/sfx/sfx_combat_hit_heavy.wav"
const SFX_UNIT_DEATH: String = "res://audio/sfx/sfx_combat_unit_death.wav"
const SFX_BATTLE_VICTORY: String = "res://audio/sfx/sfx_battle_victory.wav"
const SFX_BATTLE_DEFEAT: String = "res://audio/sfx/sfx_battle_defeat.wav"
const SFX_UI_PAUSE: String = "res://audio/sfx/sfx_ui_pause.wav"
const SFX_UI_RESUME: String = "res://audio/sfx/sfx_ui_resume.wav"
const SFX_UI_SPEED_CHANGE: String = "res://audio/sfx/sfx_ui_speed_change.wav"

# ─── Damage Tier Thresholds ──────────────────────────────────────────
##
## Mirrors the FloatingDamageLabel tier table (v0.0.17) so visual and
## audio feedback agree on what counts as "big". Not imported from
## that class because we want the routing module to be standalone
## (no transitive load of UI nodes during headless test).

const HIT_TIER_LIGHT_MAX: int = 29
const HIT_TIER_MEDIUM_MAX: int = 79

# ─── Throttle Window ─────────────────────────────────────────────────

## Minimum interval (seconds) between two plays of the same SFX.
## Tunable via const for the same reason FloatingDamageLabel locks
## its constants — visual/audio "feel" is dialed in by hand and any
## change should be deliberate.
const THROTTLE_INTERVAL_S: float = 0.05  # 50ms


# ─── Routing helpers (static) ────────────────────────────────────────


## Route a damage event to the appropriate hit-tier SFX path.
## amount thresholds match FloatingDamageLabel.classify_tier:
##   <=29  -> light
##    30-79 -> medium
##   >=80   -> heavy
##
## amount <= 0 is silently mapped to "" (no sound). The path is
## intentional; FloatingDamageLabel does the same for negative
## values, so visual + audio paths agree on "no event".
static func route_unit_damaged(amount: int) -> String:
	if amount <= 0:
		return ""
	if amount <= HIT_TIER_LIGHT_MAX:
		return SFX_HIT_LIGHT
	if amount <= HIT_TIER_MEDIUM_MAX:
		return SFX_HIT_MEDIUM
	return SFX_HIT_HEAVY


## Route a unit-death event. There's only one death sound for now —
## future extensions could split by faction (friendly death = somber
## "ouch", enemy death = triumphant "splat") but that's M2/M3 polish.
static func route_unit_died() -> String:
	return SFX_UNIT_DEATH


## Route a battle-end event. victor is the same string the Result
## Panel sees ("victory" / "defeat"); anything else (e.g. a future
## "draw") returns "" so the Conductor stays silent rather than
## guessing.
static func route_battle_ended(victor: String) -> String:
	if victor == "victory":
		return SFX_BATTLE_VICTORY
	if victor == "defeat":
		return SFX_BATTLE_DEFEAT
	return ""


## Route a pause-state-change event. Both pause and resume produce
## sound (different short clicks) — silence on resume would feel
## broken since pause makes a sound.
static func route_battle_paused() -> String:
	return SFX_UI_PAUSE


static func route_battle_resumed() -> String:
	return SFX_UI_RESUME


## Route a speed-change event. We don't differentiate among speed
## tiers (0.5×/1×/2×/4× all produce the same UI click) — the visible
## SpeedLabel + button highlight is the actual "what tier" feedback.
static func route_battle_speed_changed() -> String:
	return SFX_UI_SPEED_CHANGE


# ─── Throttle helper (static) ────────────────────────────────────────

## Decide whether `path` should play given `last_play_times` (a
## Dictionary mapping path -> last play timestamp in seconds) and the
## current timestamp `now_s`.
##
## Returns true if either:
##   - path has never been played (not in dict), or
##   - now_s - last_play_times[path] >= THROTTLE_INTERVAL_S.
##
## Updating the map happens in the Conductor (this helper stays
## pure). The empty-path case ("") returns false — empty path means
## "no sound for this event", and we never want to record a play
## timestamp against the empty key.
static func should_play(
	path: String, last_play_times: Dictionary, now_s: float
) -> bool:
	if path == "":
		return false
	if not last_play_times.has(path):
		return true
	var elapsed: float = now_s - float(last_play_times[path])
	return elapsed >= THROTTLE_INTERVAL_S
