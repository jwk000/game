extends GutTest
##
## Unit tests for BattleHudTopBar (v0.0.11 T120-B).
##
## BattleHudTopBar is the pure-function helper that drives the battle
## HUD top bar's kill-counter and duration-timer labels. All three
## methods (format_duration_mmss / build_kill_text / tick_elapsed) are
## `static`, so we exercise them directly via the class_name without
## instantiating the helper, BattleScene, or any UI nodes.
##
## Coverage targets:
##   - duration formatting: zero, sub-second, exact-minute, multi-minute,
##     edge cases (negative, NaN/INF guard)
##   - kill-text formatting: zero/zero, asymmetric counts, negative-input
##     clamp (defensive)
##   - elapsed accumulator: normal tick, frozen tick, negative-delta guard,
##     speed-multiplier neutrality (we don't multiply delta inside the
##     helper — caller passes raw delta)


# ─── Duration Formatting ─────────────────────────────────────────────────────

func test_format_duration_zero():
	assert_eq(BattleHudTopBar.format_duration_mmss(0.0), "00:00",
		"0 s should render as 00:00")


func test_format_duration_subsecond_floors():
	# Floor convention matches WC3 score-screen + result-panel duration_ms
	# (which int-truncates on display). 0.97 s → "00:00", not "00:01".
	assert_eq(BattleHudTopBar.format_duration_mmss(0.97), "00:00",
		"sub-second seconds should floor to 00:00")
	assert_eq(BattleHudTopBar.format_duration_mmss(4.97), "00:04",
		"4.97 s should floor to 00:04")


func test_format_duration_exact_minute():
	assert_eq(BattleHudTopBar.format_duration_mmss(60.0), "01:00",
		"60 s should render as 01:00")


func test_format_duration_multi_minute():
	# Standard battle reasonable duration: ~30-90 s; test 1 m 5 s.
	assert_eq(BattleHudTopBar.format_duration_mmss(65.0), "01:05",
		"65 s should render as 01:05")
	# Long-game stress: 12 m 34 s — past the 1-hour mark we don't
	# promote to HH:MM:SS; verify we don't overflow into 0:00.
	assert_eq(BattleHudTopBar.format_duration_mmss(754.0), "12:34",
		"754 s should render as 12:34")


func test_format_duration_negative_returns_zero():
	# Defensive — engine never gives negative seconds, but a test
	# fixture or future feature (replay scrub) might. Should NOT
	# render "-1:-1" or crash.
	assert_eq(BattleHudTopBar.format_duration_mmss(-5.0), "00:00",
		"negative seconds should clamp to 00:00")


func test_format_duration_nan_inf_guard():
	# NaN can leak in if a caller divides by zero somewhere upstream.
	assert_eq(BattleHudTopBar.format_duration_mmss(NAN), "00:00",
		"NaN should clamp to 00:00")
	assert_eq(BattleHudTopBar.format_duration_mmss(INF), "00:00",
		"INF should clamp to 00:00")


# ─── Kill-Text Formatting ────────────────────────────────────────────────────

func test_build_kill_text_zero_zero():
	# Counter never disappears at 0/0 — players need to notice the
	# moment it ticks up to 1.
	assert_eq(BattleHudTopBar.build_kill_text(0, 0), "⚔ 0 : 0",
		"0/0 should render as the zero-counter")


func test_build_kill_text_asymmetric():
	# Friendly_kills first, enemy_kills second — i.e. left-of-colon
	# is "what the player has done" so it reads naturally.
	assert_eq(BattleHudTopBar.build_kill_text(3, 1), "⚔ 3 : 1",
		"3 friendly kills, 1 enemy kill should be '⚔ 3 : 1'")


func test_build_kill_text_negative_clamps():
	# Defensive — should never happen (counters are accumulators
	# that only increment), but a regression that decrements would
	# produce confusing -1 values; clamp to 0 instead.
	assert_eq(BattleHudTopBar.build_kill_text(-1, -3), "⚔ 0 : 0",
		"negative kill counts should clamp to 0")


# ─── Elapsed Accumulator ─────────────────────────────────────────────────────

func test_tick_elapsed_normal():
	var next: float = BattleHudTopBar.tick_elapsed(2.5, 0.1, false)
	assert_almost_eq(next, 2.6, 0.0001,
		"normal tick should add delta to prev_seconds")


func test_tick_elapsed_frozen():
	# Pause / battle-end semantics: frozen=true means the value
	# stays put regardless of delta.
	var next: float = BattleHudTopBar.tick_elapsed(7.5, 0.5, true)
	assert_eq(next, 7.5,
		"frozen tick should leave prev_seconds unchanged")


func test_tick_elapsed_negative_delta_guard():
	# Engine never gives negative delta but a misconfigured test
	# fixture could; we guard so a negative tick doesn't rewind
	# the timer (would be a strange UX bug to debug).
	var next: float = BattleHudTopBar.tick_elapsed(3.0, -0.1, false)
	assert_eq(next, 3.0,
		"negative delta should leave prev_seconds unchanged")


func test_tick_elapsed_zero_initial():
	# Battle start: from 0 with a 16 ms frame → 0.016.
	var next: float = BattleHudTopBar.tick_elapsed(0.0, 0.016, false)
	assert_almost_eq(next, 0.016, 0.0001,
		"first tick from zero should equal delta")
