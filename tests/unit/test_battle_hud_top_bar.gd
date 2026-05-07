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


# ─── Speed-Text Formatting (v0.0.13 T120-D) ─────────────────────────────────

func test_build_speed_text_paused_overrides_speed():
	# Pause is a display override — even at 4× the label flips to "⏸"
	# because that's the state the player most needs to see.
	assert_eq(BattleHudTopBar.build_speed_text(4.0, true), "⏸",
		"paused overrides any speed multiplier with the pause glyph")
	assert_eq(BattleHudTopBar.build_speed_text(1.0, true), "⏸",
		"paused at 1× still shows the pause glyph")


func test_build_speed_text_half_speed():
	# Only 0.5× renders with a decimal; the other tiers are integers.
	assert_eq(BattleHudTopBar.build_speed_text(0.5, false), "⏱ 0.5×",
		"0.5× tier should render the decimal multiplier")


func test_build_speed_text_integer_tiers():
	assert_eq(BattleHudTopBar.build_speed_text(1.0, false), "⏱ 1×",
		"1× tier should render '⏱ 1×' (no decimal)")
	assert_eq(BattleHudTopBar.build_speed_text(2.0, false), "⏱ 2×",
		"2× tier should render '⏱ 2×'")
	assert_eq(BattleHudTopBar.build_speed_text(4.0, false), "⏱ 4×",
		"4× tier should render '⏱ 4×'")


func test_build_speed_text_snaps_off_tier_input():
	# A stray 1.7× from somewhere weird should snap to the closest
	# allowed tier (2.0 here) rather than render "⏱ 2×" raw or refuse.
	assert_eq(BattleHudTopBar.build_speed_text(1.7, false), "⏱ 2×",
		"1.7× should snap to nearest tier (2×)")
	# 0.6 is closer to 0.5 than to 1.0.
	assert_eq(BattleHudTopBar.build_speed_text(0.6, false), "⏱ 0.5×",
		"0.6× should snap to 0.5× tier")


func test_build_speed_text_invalid_input_safe_default():
	# 0 / negative / NaN / INF all default to 1× rather than producing
	# "⏱ 0×" or "⏱ -1×" (would imply something bad about TimeManager).
	assert_eq(BattleHudTopBar.build_speed_text(0.0, false), "⏱ 1×",
		"0× input should fall back to 1×")
	assert_eq(BattleHudTopBar.build_speed_text(-1.5, false), "⏱ 1×",
		"negative input should fall back to 1×")
	assert_eq(BattleHudTopBar.build_speed_text(NAN, false), "⏱ 1×",
		"NaN input should fall back to 1×")
	assert_eq(BattleHudTopBar.build_speed_text(INF, false), "⏱ 1×",
		"INF input should fall back to 1×")


# ─── Speed-Color Classification (v0.0.13 T120-D) ────────────────────────────

func test_classify_speed_color_paused_is_gray():
	# Paused is a low-contrast gray — "the world is on hold".
	var c: Color = BattleHudTopBar.classify_speed_color(2.0, true)
	assert_almost_eq(c.r, 0.60, 0.001, "paused.r should be muted gray")
	assert_almost_eq(c.g, 0.63, 0.001, "paused.g should be muted gray")
	assert_almost_eq(c.b, 0.66, 0.001, "paused.b should be muted gray")


func test_classify_speed_color_half_is_teal():
	var c: Color = BattleHudTopBar.classify_speed_color(0.5, false)
	# Cool-teal slow-mo bucket: high blue + green, low red.
	assert_lt(c.r, 0.70, "0.5× red should be low (teal)")
	assert_gt(c.g, 0.80, "0.5× green should be high (teal)")
	assert_gt(c.b, 0.85, "0.5× blue should be high (teal)")


func test_classify_speed_color_one_and_two_share_purple():
	# 1× and 2× are the resting "in the flow" tiers — same warm purple
	# so the player doesn't feel the color flicker while doing routine
	# 1↔2 swaps. Only 4× (alert) and 0.5× (slow) break out.
	var c1: Color = BattleHudTopBar.classify_speed_color(1.0, false)
	var c2: Color = BattleHudTopBar.classify_speed_color(2.0, false)
	assert_almost_eq(c1.r, c2.r, 0.001, "1× and 2× should share red")
	assert_almost_eq(c1.g, c2.g, 0.001, "1× and 2× should share green")
	assert_almost_eq(c1.b, c2.b, 0.001, "1× and 2× should share blue")
	# Sanity-check the purple bucket itself.
	assert_gt(c1.r, 0.70, "purple.r should be warm")
	assert_lt(c1.g, 0.70, "purple.g should be lower than r")
	assert_gt(c1.b, 0.85, "purple.b should be high")


func test_classify_speed_color_four_is_alert_orange():
	# 4× is the whole reason this label exists — players forget they
	# cranked SpeedPanel up to 4× and wonder why fights end in 2 s. The
	# orange must be visibly different from purple/teal/gray to grab
	# attention.
	var c: Color = BattleHudTopBar.classify_speed_color(4.0, false)
	assert_gt(c.r, 0.95, "4× red should be saturated (orange)")
	assert_gt(c.g, 0.65, "4× green should be mid-high (orange)")
	assert_lt(c.b, 0.40, "4× blue should be low (orange, not purple)")


func test_classify_speed_color_paused_overrides_alert():
	# Pause display override extends to color too — even at 4× a paused
	# label is gray, not alert orange.
	var c: Color = BattleHudTopBar.classify_speed_color(4.0, true)
	assert_almost_eq(c.r, 0.60, 0.001, "paused at 4× must still be gray.r")
	# Distinct from the orange the same speed produces unpaused.
	var c_active: Color = BattleHudTopBar.classify_speed_color(4.0, false)
	assert_ne(c.r, c_active.r, "paused 4× and active 4× must differ")


func test_classify_speed_color_invalid_input_falls_back_to_purple():
	# 0 / NaN / INF all snap to 1× internally, so the color is the
	# resting purple bucket. Verify the safe-default path doesn't leak
	# a wrong color (e.g. "no purple" because the snap returned 0).
	var c: Color = BattleHudTopBar.classify_speed_color(0.0, false)
	assert_gt(c.r, 0.70, "0× safe-default should land on purple.r")
	assert_lt(c.g, 0.70, "0× safe-default should land on purple.g")
	assert_gt(c.b, 0.85, "0× safe-default should land on purple.b")
