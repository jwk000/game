extends GutTest
##
## Unit tests for BattleSfxRouter (v0.0.20 T133).
##
## All assertions are pure-function: BattleSfxRouter has no instance
## state, every method is static. Tests cover:
##   - route_unit_damaged: tier dispatch by amount + edge cases
##   - route_unit_died / route_battle_paused / etc.: simple constants
##   - route_battle_ended: victor string dispatch
##   - should_play: throttle policy under various history conditions
##   - SFX path constants are locked (in case the audio sub-team
##     re-bakes filenames).

const RouterScript: GDScript = preload(
	"res://scripts/audio/battle_sfx_router.gd"
)


# ─── route_unit_damaged ──────────────────────────────────────────────


func test_route_unit_damaged_zero_returns_empty():
	# Zero damage isn't a hit — the visual layer (FloatingDamageLabel)
	# also bails early on amount<=0; the audio layer must agree.
	assert_eq(
		RouterScript.route_unit_damaged(0), "",
		"amount=0 should not produce sound"
	)


func test_route_unit_damaged_negative_returns_empty():
	# Defensive: a regression that fires unit_damaged with a negative
	# amount (e.g. healing event mis-routed) shouldn't pop a hit
	# sound. Returning empty mirrors FloatingDamageLabel.classify_tier
	# which clamps negative inputs.
	assert_eq(
		RouterScript.route_unit_damaged(-10), "",
		"negative amount should not produce sound"
	)


func test_route_unit_damaged_light_tier():
	# Anything in 1..29 -> light hit.
	for amount in [1, 15, 29]:
		assert_eq(
			RouterScript.route_unit_damaged(amount),
			RouterScript.SFX_HIT_LIGHT,
			"amount %d should route to light hit SFX" % amount
		)


func test_route_unit_damaged_medium_tier():
	# 30..79 -> medium hit. Includes the lower threshold to lock
	# the boundary against off-by-one regressions.
	for amount in [30, 50, 79]:
		assert_eq(
			RouterScript.route_unit_damaged(amount),
			RouterScript.SFX_HIT_MEDIUM,
			"amount %d should route to medium hit SFX" % amount
		)


func test_route_unit_damaged_heavy_tier():
	# 80+ -> heavy hit. 500 is well beyond any v0.0.3 unit's ATK,
	# locking the upper open-ended branch.
	for amount in [80, 165, 500]:
		assert_eq(
			RouterScript.route_unit_damaged(amount),
			RouterScript.SFX_HIT_HEAVY,
			"amount %d should route to heavy hit SFX" % amount
		)


# ─── route_unit_died / route_battle_paused / route_battle_resumed /  ─
# ─── route_battle_speed_changed ─────────────────────────────────────


func test_route_unit_died_returns_death_sfx():
	assert_eq(
		RouterScript.route_unit_died(), RouterScript.SFX_UNIT_DEATH,
		"unit_died routes to the unified death sound"
	)


func test_route_battle_paused_routes_to_ui_pause():
	assert_eq(
		RouterScript.route_battle_paused(), RouterScript.SFX_UI_PAUSE,
		"pause routes to UI pause sfx"
	)


func test_route_battle_resumed_routes_to_ui_resume():
	# Distinct from pause — resume must produce its own sound (not
	# silence; silent resume after sounded pause feels broken).
	assert_eq(
		RouterScript.route_battle_resumed(), RouterScript.SFX_UI_RESUME,
		"resume routes to UI resume sfx"
	)
	assert_ne(
		RouterScript.route_battle_resumed(),
		RouterScript.route_battle_paused(),
		"resume and pause SFX must be different paths"
	)


func test_route_battle_speed_changed_returns_ui_speed():
	# All four tiers (0.5×/1×/2×/4×) share one click. The visible
	# SpeedLabel + button highlight is the actual "what tier"
	# feedback — the sound just confirms the input registered.
	assert_eq(
		RouterScript.route_battle_speed_changed(),
		RouterScript.SFX_UI_SPEED_CHANGE,
		"speed change routes to UI speed sfx (one path for all tiers)"
	)


# ─── route_battle_ended ──────────────────────────────────────────────


func test_route_battle_ended_victory():
	assert_eq(
		RouterScript.route_battle_ended("victory"),
		RouterScript.SFX_BATTLE_VICTORY,
		"'victory' victor maps to victory SFX"
	)


func test_route_battle_ended_defeat():
	assert_eq(
		RouterScript.route_battle_ended("defeat"),
		RouterScript.SFX_BATTLE_DEFEAT,
		"'defeat' victor maps to defeat SFX"
	)


func test_route_battle_ended_unknown_victor_silent():
	# Future-proof: a hypothetical "draw" / "abort" / "" outcome
	# must NOT pick one of the existing SFX (which would feel wrong).
	# Silent is the conservative default; once a real third outcome
	# lands, add a route + a test together.
	for victor in ["draw", "abort", "", "truce"]:
		assert_eq(
			RouterScript.route_battle_ended(victor), "",
			"unknown victor '%s' must route to '' (silent)" % victor
		)


# ─── should_play (throttle) ──────────────────────────────────────────


func test_should_play_empty_path_returns_false():
	# Empty path is the "no sound for this event" signal — never
	# play, regardless of history / now.
	assert_false(
		RouterScript.should_play("", {}, 0.0),
		"empty path always returns false"
	)


func test_should_play_first_time_returns_true():
	# Path never seen before -> definitely play.
	var history: Dictionary = {}
	assert_true(
		RouterScript.should_play("res://audio/sfx/x.wav", history, 0.0),
		"first play of a path should always be allowed"
	)


func test_should_play_within_throttle_window_returns_false():
	# Played 30ms ago, throttle is 50ms -> deny.
	var history: Dictionary = {"res://audio/sfx/x.wav": 0.0}
	assert_false(
		RouterScript.should_play("res://audio/sfx/x.wav", history, 0.030),
		"replay within 50ms window must be denied"
	)


func test_should_play_at_throttle_threshold_returns_true():
	# Exactly 50ms gap -> allow (>= boundary). Locks the inclusive
	# threshold against an off-by-one to strict ">".
	var history: Dictionary = {"res://audio/sfx/x.wav": 0.0}
	assert_true(
		RouterScript.should_play(
			"res://audio/sfx/x.wav", history,
			RouterScript.THROTTLE_INTERVAL_S
		),
		"replay exactly at the throttle interval must be allowed"
	)


func test_should_play_past_throttle_window_returns_true():
	# 100ms gap, throttle is 50ms -> allow.
	var history: Dictionary = {"res://audio/sfx/x.wav": 0.0}
	assert_true(
		RouterScript.should_play("res://audio/sfx/x.wav", history, 0.100),
		"replay past the throttle window must be allowed"
	)


func test_should_play_independent_paths_dont_throttle_each_other():
	# Each SFX has its own throttle bucket — playing the heavy hit
	# doesn't suppress a light hit at the same instant.
	var history: Dictionary = {"res://audio/sfx/heavy.wav": 0.0}
	assert_true(
		RouterScript.should_play("res://audio/sfx/light.wav", history, 0.001),
		"different paths must throttle independently"
	)


# ─── Constants Lock ──────────────────────────────────────────────────


func test_sfx_path_constants_locked():
	# Lock the routing table so a rename in audio/sfx/ requires
	# updating both the const + this test in lockstep.
	assert_eq(RouterScript.SFX_HIT_LIGHT,
		"res://audio/sfx/sfx_combat_hit_light.wav")
	assert_eq(RouterScript.SFX_HIT_MEDIUM,
		"res://audio/sfx/sfx_combat_hit_medium.wav")
	assert_eq(RouterScript.SFX_HIT_HEAVY,
		"res://audio/sfx/sfx_combat_hit_heavy.wav")
	assert_eq(RouterScript.SFX_UNIT_DEATH,
		"res://audio/sfx/sfx_combat_unit_death.wav")
	assert_eq(RouterScript.SFX_BATTLE_VICTORY,
		"res://audio/sfx/sfx_battle_victory.wav")
	assert_eq(RouterScript.SFX_BATTLE_DEFEAT,
		"res://audio/sfx/sfx_battle_defeat.wav")
	assert_eq(RouterScript.SFX_UI_PAUSE,
		"res://audio/sfx/sfx_ui_pause.wav")
	assert_eq(RouterScript.SFX_UI_RESUME,
		"res://audio/sfx/sfx_ui_resume.wav")
	assert_eq(RouterScript.SFX_UI_SPEED_CHANGE,
		"res://audio/sfx/sfx_ui_speed_change.wav")


func test_throttle_interval_constant_locked():
	assert_almost_eq(
		float(RouterScript.THROTTLE_INTERVAL_S), 0.05, 0.001,
		"50ms throttle window keeps soundscape legible during 8v8"
	)


func test_tier_thresholds_match_floating_damage_label():
	# Audio + visual tiers must agree. If FloatingDamageLabel re-tunes
	# its thresholds, this test catches the drift.
	const FloatingLabelScript: GDScript = preload(
		"res://scripts/ui/floating_damage_label.gd"
	)
	assert_eq(
		int(RouterScript.HIT_TIER_LIGHT_MAX),
		int(FloatingLabelScript.TIER_NORMAL_MAX),
		"audio light/medium boundary must match visual normal/big"
	)
	assert_eq(
		int(RouterScript.HIT_TIER_MEDIUM_MAX),
		int(FloatingLabelScript.TIER_BIG_MAX),
		"audio medium/heavy boundary must match visual big/major"
	)
