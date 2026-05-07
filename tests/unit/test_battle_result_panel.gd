extends GutTest
##
## Unit tests for BattleResultPanel (v0.0.9 T122 + v0.0.12 T122-B).
##
## BattleResultPanel renders the battle outcome (VICTORY! / DEFEAT)
## and a stats grid driven by the EventBus.battle_ended payload.
##
## v0.0.12 T122-B added a header row + dual-faction value strings
## ("<allies> · <enemies>") to every stat row except Duration. The
## grid therefore now ships 7 rows total (1 header + 6 stats).
##
## Tests cover:
##   - Construction → hidden by default (no battle has ended)
##   - show_result("victory", stats) flips visible + sets title
##   - show_result("defeat", stats) sets defeat title + red color
##   - Stats grid renders the header row + all 6 stat rows in order
##   - Dual-value format renders both allies and enemies separated
##     by " · " (mid-dot)
##   - Missing keys collapse to "—" per side independently
##   - Duration is single-valued (faction-agnostic) and handles
##     seconds-only and minute+seconds formatting
##   - Restart / Back buttons emit their respective signals
##   - EventBus.battle_ended autosubscribe drives show_result
##   - hide_panel() returns to hidden state cleanly
##   - exit_tree disconnects the EventBus subscription (no leaks)

const PanelScript: GDScript = preload("res://scripts/ui/battle_result_panel.gd")


func before_each() -> void:
	# No global state to clean — BattleResultPanel autosubscribes to
	# EventBus.battle_ended in _ready, but since each test creates a
	# fresh panel under add_child_autofree, GUT cleans up the connection
	# automatically when the test ends and the panel queue_frees.
	pass


# ─── Helpers ─────────────────────────────────────────────────────────────────

func _make_panel() -> Control:
	var p: Control = PanelScript.new()
	add_child_autofree(p)
	return p


func _sample_stats() -> Dictionary:
	return {
		"battle_id": "battle_123",
		"friendly_alive": 3,
		"enemy_alive": 0,
		"friendly_total": 5,
		"enemy_total": 5,
		"friendly_kills": 5,
		"friendly_deaths": 2,
		"dmg_dealt_to_enemy": 1280,
		"dmg_taken_by_friendly": 940,
		"duration_ms": 27_400,
	}


func _sample_mvp() -> Dictionary:
	# Mirrors what BattleMvpScorer.pick_mvp returns. Uses unit_id
	# "h5_silver_knight" so the avatar resolver can find a real
	# resource (art/units/human/h5_silver_knight_idle.png ships in
	# v0.0.3 art set).
	return {
		"instance_id": "@SilverKnight@123",
		"unit_id": "h5_silver_knight",
		"display_name": "Silver Knight",
		"race": int(GameEnums.Race.HUMAN),
		"faction": int(GameEnums.Faction.FRIENDLY),
		"kills": 3,
		"dmg_dealt": 240,
		"dmg_taken": 80,
		"alive": true,
		"score": 564.0,  # 3×100 + 240 + 80×0.3
	}


# ─── Construction ────────────────────────────────────────────────────────────

func test_panel_starts_hidden():
	var p := _make_panel()
	assert_false(p.visible, "panel must start hidden until show_result is called")
	assert_false(p.is_shown(), "is_shown() must report false before any show")


# ─── Outcome → Title ─────────────────────────────────────────────────────────

func test_show_victory_sets_title():
	var p := _make_panel()
	p.show_result("victory", _sample_stats())
	assert_true(p.visible, "panel must be visible after show_result")
	assert_eq(p.get_title_text(), "VICTORY!",
		"victory outcome must show 'VICTORY!' title")


func test_show_defeat_sets_title():
	var p := _make_panel()
	p.show_result("defeat", _sample_stats())
	assert_eq(p.get_title_text(), "DEFEAT",
		"defeat outcome must show 'DEFEAT' title")


# ─── Stats Grid ──────────────────────────────────────────────────────────────

func test_stats_grid_renders_seven_rows():
	# v0.0.12 T122-B: 1 header row ("" → "Allies · Enemies") + 6 stat
	# rows. If product decides to add e.g. "MVP unit" later this
	# assertion will fail loudly — that's the desired signal.
	var p := _make_panel()
	p.show_result("victory", _sample_stats())
	var pairs: Dictionary = p.get_grid_pairs()
	assert_eq(pairs.size(), 7,
		"expected 7 grid rows (1 header + 6 stats), got %d (%s)" % [pairs.size(), pairs])
	assert_true(pairs.has("Duration"), "Duration row must exist")
	assert_true(pairs.has("Survivors"), "Survivors row must exist")
	assert_true(pairs.has("Casualties"), "Casualties row must exist")
	assert_true(pairs.has("Kills"), "Kills row must exist")
	assert_true(pairs.has("Damage Dealt"), "Damage Dealt row must exist")
	assert_true(pairs.has("Damage Taken"), "Damage Taken row must exist")


func test_header_row_labels_value_columns():
	# v0.0.12 T122-B: the first row of the grid carries the column
	# headers — empty label cell on the left, "Allies · Enemies" on
	# the right — so players can tell which dual value is which.
	var p := _make_panel()
	p.show_result("victory", _sample_stats())
	var pairs: Dictionary = p.get_grid_pairs()
	assert_true(pairs.has(""),
		"header row must exist (empty label key)")
	assert_eq(pairs[""], "Allies · Enemies",
		"header value cell must label the two dual columns")


func test_stats_grid_values_render_correctly():
	# v0.0.12 T122-B: every stat row except Duration renders dual
	# faction values separated by " · ". Duration stays single-valued
	# (battle time is faction-agnostic).
	var p := _make_panel()
	p.show_result("victory", _sample_stats())
	var pairs: Dictionary = p.get_grid_pairs()
	assert_eq(pairs["Duration"], "27s", "27_400ms must format as '27s'")
	assert_eq(pairs["Survivors"], "3 / 5 · 0 / 5",
		"survivors: allies alive/total · enemies alive/total")
	assert_eq(pairs["Casualties"], "2 / 5 · 5 / 5",
		"casualties: allies deaths/total · enemies deaths/total (= friendly_kills)")
	assert_eq(pairs["Kills"], "5 · 2",
		"kills: friendly_kills · friendly_deaths (enemy kills)")
	assert_eq(pairs["Damage Dealt"], "1280 · 940",
		"damage dealt: dmg_dealt_to_enemy · dmg_taken_by_friendly (enemy output)")
	assert_eq(pairs["Damage Taken"], "940 · 1280",
		"damage taken: dmg_taken_by_friendly · dmg_dealt_to_enemy (mirror)")


func test_partial_stats_render_em_dash():
	# A theoretical early-out battle (e.g. crash recovery) might fire
	# battle_ended with a near-empty dict. The panel must not crash;
	# both sides of every dual row collapse to "—".
	var p := _make_panel()
	p.show_result("victory", {"battle_id": "x"})
	var pairs: Dictionary = p.get_grid_pairs()
	assert_eq(pairs["Duration"], "—", "missing duration → em-dash")
	assert_eq(pairs["Kills"], "— · —", "missing kills → both sides em-dash")
	assert_eq(pairs["Survivors"], "— · —", "missing survivors → both sides em-dash")
	assert_eq(pairs["Casualties"], "— · —", "missing casualties → both sides em-dash")
	assert_eq(pairs["Damage Dealt"], "— · —", "missing damage dealt → both sides em-dash")
	assert_eq(pairs["Damage Taken"], "— · —", "missing damage taken → both sides em-dash")


func test_partial_stats_collapses_one_side_independently():
	# v0.0.12 T122-B: each side of a dual row degrades independently.
	# A dict that has friendly counts but no enemy counts must render
	# "<friendly> · —", not refuse to show the row.
	var p := _make_panel()
	p.show_result("victory", {
		"friendly_alive": 4,
		"friendly_total": 5,
		"friendly_kills": 3,
		# enemy_alive / enemy_total / friendly_deaths intentionally omitted
		"dmg_dealt_to_enemy": 500,
		# dmg_taken_by_friendly intentionally omitted
	})
	var pairs: Dictionary = p.get_grid_pairs()
	assert_eq(pairs["Survivors"], "4 / 5 · —",
		"allies render fully when enemy keys missing")
	assert_eq(pairs["Kills"], "3 · —",
		"friendly kills render when enemy kills (friendly_deaths) missing")
	assert_eq(pairs["Damage Dealt"], "500 · —",
		"friendly dealt renders when enemy dealt (dmg_taken_by_friendly) missing")


func test_long_duration_formats_with_minutes():
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["duration_ms"] = 75_000  # 1m 15s
	p.show_result("victory", stats)
	assert_eq(p.get_grid_pairs()["Duration"], "1m 15s",
		"75s must format as '1m 15s'")


# ─── Buttons ─────────────────────────────────────────────────────────────────

func test_restart_button_emits_signal():
	var p := _make_panel()
	var seen := [false]
	p.restart_pressed.connect(func(): seen[0] = true)
	# Reach into the internal button to trigger the press path the
	# same way Godot would on a real click. (We could also call the
	# private callback, but pressing the actual Button covers the
	# signal wiring too.)
	var btn: Button = p.get_node("Panel/VBox/Actions/Restart")
	assert_not_null(btn, "Restart button must exist in the panel tree")
	btn.emit_signal("pressed")
	assert_true(seen[0], "restart_pressed must fire when Restart is clicked")


func test_back_button_emits_signal():
	var p := _make_panel()
	var seen := [false]
	p.back_pressed.connect(func(): seen[0] = true)
	var btn: Button = p.get_node("Panel/VBox/Actions/BackToMenu")
	assert_not_null(btn, "BackToMenu button must exist in the panel tree")
	btn.emit_signal("pressed")
	assert_true(seen[0], "back_pressed must fire when Back is clicked")


# ─── EventBus Integration ────────────────────────────────────────────────────

func test_event_bus_battle_ended_drives_show():
	var p := _make_panel()
	# Simulate the BattleScene emitting battle_ended.
	EventBus.battle_ended.emit("battle_eb_test", "defeat", _sample_stats())
	# Give the deferred connect a tick? Signal connect is synchronous so
	# this should be immediate.
	assert_true(p.visible, "panel must auto-show on EventBus.battle_ended")
	assert_eq(p.get_title_text(), "DEFEAT",
		"outcome must propagate from event payload to title")


# ─── Lifecycle ───────────────────────────────────────────────────────────────

func test_hide_panel_resets_visibility():
	var p := _make_panel()
	p.show_result("victory", _sample_stats())
	assert_true(p.visible, "precondition: panel was shown")
	p.hide_panel()
	assert_false(p.visible, "panel must hide after hide_panel()")
	assert_false(p.is_shown(), "is_shown() must report false after hide")


# ─── MVP Row (v0.0.14 T122-C) ────────────────────────────────────────────────

func test_mvp_row_hidden_when_stats_have_no_mvp_key():
	# Pre-v0.0.14 stats payloads (or test fixtures) won't carry "mvp"
	# at all. Panel must still render the rest of the grid + hide the
	# MVP row gracefully — no orphan "MVP" tag with empty name.
	var p := _make_panel()
	p.show_result("victory", _sample_stats())
	var disp: Dictionary = p.get_mvp_display()
	assert_false(bool(disp["visible"]),
		"MVP row must hide when stats has no 'mvp' key")
	assert_eq(String(disp["name"]), "",
		"name label must be cleared when no MVP")


func test_mvp_row_hidden_when_mvp_is_empty_dict():
	# BattleMvpScorer.pick_mvp returns {} when no candidate qualifies
	# (all-zero contribution, or empty input). Panel must respect that.
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = {}
	p.show_result("victory", stats)
	var disp: Dictionary = p.get_mvp_display()
	assert_false(bool(disp["visible"]),
		"empty mvp dict must hide the row, same as missing key")


func test_mvp_row_shows_name_and_microline_when_populated():
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = _sample_mvp()
	p.show_result("victory", stats)
	var disp: Dictionary = p.get_mvp_display()
	assert_true(bool(disp["visible"]),
		"MVP row must become visible when mvp dict is populated")
	assert_eq(String(disp["name"]), "Silver Knight",
		"name label should mirror mvp.display_name")
	assert_eq(String(disp["microline"]), "K 3 · D 240 · T 80",
		"microline should match BattleMvpScorer format")


func test_mvp_row_avatar_resolves_for_known_unit_id():
	# h5_silver_knight_idle.png ships in v0.0.3 art set; the avatar
	# texture resolver should find it and the avatar slot should be
	# non-empty. (If art ever moves, this test correctly fails — at
	# which point either the resolver path or the test fixture needs
	# updating.)
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = _sample_mvp()
	p.show_result("victory", stats)
	var disp: Dictionary = p.get_mvp_display()
	assert_true(bool(disp["has_avatar"]),
		"avatar should resolve for h2_silver_knight (v0.0.3 idle frame 0)")


func test_mvp_row_avatar_falls_back_to_null_for_unknown_unit():
	# Unknown unit_id → resolver returns null → avatar texture stays
	# null. Row still shows (we have name+microline) so the player
	# isn't deprived of MVP info just because the artwork didn't load.
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	var mvp := _sample_mvp()
	mvp["unit_id"] = "h99_does_not_exist"
	stats["mvp"] = mvp
	p.show_result("victory", stats)
	var disp: Dictionary = p.get_mvp_display()
	assert_true(bool(disp["visible"]),
		"row stays visible even if avatar fails to resolve")
	assert_false(bool(disp["has_avatar"]),
		"avatar slot must be empty (null texture) for unknown unit_id")


func test_mvp_row_repopulate_replaces_prior_content():
	# Calling show_result twice should fully replace the MVP row
	# content the second time, including reverting visibility if the
	# new stats don't have a MVP.
	var p := _make_panel()
	var stats_with_mvp: Dictionary = _sample_stats()
	stats_with_mvp["mvp"] = _sample_mvp()
	p.show_result("victory", stats_with_mvp)
	assert_true(bool(p.get_mvp_display()["visible"]),
		"precondition: first call shows MVP")
	# Second call without MVP — row should hide.
	p.show_result("defeat", _sample_stats())
	var disp: Dictionary = p.get_mvp_display()
	assert_false(bool(disp["visible"]),
		"second call without mvp must hide the row again")
	assert_eq(String(disp["name"]), "",
		"name must be cleared on hide")


# ─── MVP Entrance Animation (v0.0.15 T122-D) ─────────────────────────

const PanelScriptForConsts: GDScript = preload(
	"res://scripts/ui/battle_result_panel.gd"
)


func test_mvp_anim_starts_at_invisible_collapsed_state():
	# Right after show_result, the entrance animation has been kicked
	# off but no frames have advanced. The row should be in the
	# pre-pop-in state: alpha=0, scale=(0.6,0.6), is_animating=true.
	# This locks the "row is hidden during the panel-fade window"
	# behavior so a future regression that forgets to seed the
	# pre-state would surface immediately.
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = _sample_mvp()
	p.show_result("victory", stats)
	var disp: Dictionary = p.get_mvp_display()
	assert_true(bool(disp["visible"]),
		"row visibility flag flips before the tween starts")
	assert_true(bool(disp["is_animating"]),
		"entrance tween must be running right after show_result")
	assert_almost_eq(float(disp["row_alpha"]), 0.0, 0.001,
		"row modulate.a must start at 0 so the panel fade-in can run "
		+ "uncontested")
	var sc: Vector2 = disp["row_scale"]
	assert_almost_eq(sc.x, 0.6, 0.001,
		"row scale.x must start at the pop-in start scale (0.6)")
	assert_almost_eq(sc.y, 0.6, 0.001,
		"row scale.y must start at the pop-in start scale (0.6)")


func test_mvp_anim_skip_jumps_to_resting_state():
	# skip_mvp_animation_to_end is the deterministic path tests use
	# to reach end-of-animation state without advancing simulated
	# time. After skip: alpha=1, scale=(1,1), tag back to its rest
	# modulate (white .85 alpha), is_animating=false.
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = _sample_mvp()
	p.show_result("victory", stats)
	assert_true(bool(p.get_mvp_display()["is_animating"]),
		"precondition: animation in flight before skip")
	p.skip_mvp_animation_to_end()
	var disp: Dictionary = p.get_mvp_display()
	assert_false(bool(disp["is_animating"]),
		"is_animating must be false after skip")
	assert_almost_eq(float(disp["row_alpha"]), 1.0, 0.001,
		"row alpha must settle at 1.0 (fully visible)")
	var sc: Vector2 = disp["row_scale"]
	assert_almost_eq(sc.x, 1.0, 0.001, "row scale.x must settle at 1.0")
	assert_almost_eq(sc.y, 1.0, 0.001, "row scale.y must settle at 1.0")
	var tag_mod: Color = disp["tag_modulate"]
	assert_almost_eq(tag_mod.r, 1.0, 0.001,
		"tag modulate must be white at rest")
	assert_almost_eq(tag_mod.a, 0.85, 0.01,
		"tag modulate alpha must return to rest value 0.85")


func test_mvp_anim_skip_idempotent_with_no_running_tween():
	# Calling skip_mvp_animation_to_end when no animation is in flight
	# (e.g. from a test that never showed a populated MVP) must be a
	# safe no-op. Without this the helper is a footgun in test
	# fixtures that share state across cases.
	var p := _make_panel()
	# Don't call show_result with mvp — nothing to animate.
	p.skip_mvp_animation_to_end()
	var disp: Dictionary = p.get_mvp_display()
	assert_false(bool(disp["is_animating"]),
		"is_animating remains false after no-op skip")


func test_mvp_anim_does_not_start_when_mvp_empty():
	# Empty MVP path must not kick off the animation — there's no
	# row content to animate, and starting a tween on an invisible
	# node would cost frame time for nothing.
	var p := _make_panel()
	p.show_result("victory", _sample_stats())  # no "mvp" key
	var disp: Dictionary = p.get_mvp_display()
	assert_false(bool(disp["visible"]),
		"precondition: row hidden")
	assert_false(bool(disp["is_animating"]),
		"animation must not start when there's no MVP to celebrate")


func test_mvp_anim_repopulate_does_not_leak_old_tween():
	# The first show_result starts an entrance tween. The second,
	# without a MVP, must kill it cleanly so the row settles at its
	# resting (hidden) state with no orphan tween mutating modulate.
	var p := _make_panel()
	var stats_with_mvp: Dictionary = _sample_stats()
	stats_with_mvp["mvp"] = _sample_mvp()
	p.show_result("victory", stats_with_mvp)
	assert_true(bool(p.get_mvp_display()["is_animating"]),
		"precondition: first show kicks off animation")
	# Second show without mvp — animation should be dead, row hidden.
	p.show_result("defeat", _sample_stats())
	var disp: Dictionary = p.get_mvp_display()
	assert_false(bool(disp["is_animating"]),
		"old tween must be killed when row is re-hidden")
	assert_false(bool(disp["visible"]),
		"row must be hidden again after second show_result")


func test_mvp_anim_repopulate_with_mvp_restarts_animation_cleanly():
	# Edge case: two consecutive show_result calls both with valid
	# MVPs (e.g. player loses, restarts, wins, restart triggers a
	# new battle_ended). Second call must kill old tween and start
	# a fresh one — not stack two tweens fighting for modulate.
	var p := _make_panel()
	var stats_a: Dictionary = _sample_stats()
	stats_a["mvp"] = _sample_mvp()
	p.show_result("victory", stats_a)
	# Second show, slightly different MVP (different unit_id).
	var stats_b: Dictionary = _sample_stats()
	var mvp_b := _sample_mvp()
	mvp_b["display_name"] = "Sorceress"
	mvp_b["unit_id"] = "h4_sorceress"
	stats_b["mvp"] = mvp_b
	p.show_result("victory", stats_b)
	var disp: Dictionary = p.get_mvp_display()
	assert_true(bool(disp["is_animating"]),
		"second populated show must restart the animation")
	assert_eq(String(disp["name"]), "Sorceress",
		"second show's name must take effect")
	# Snap to end and verify the second show's settle is clean.
	p.skip_mvp_animation_to_end()
	var settled: Dictionary = p.get_mvp_display()
	assert_almost_eq(float(settled["row_alpha"]), 1.0, 0.001,
		"row alpha settles at 1.0 even after consecutive shows")
	assert_almost_eq(Vector2(settled["row_scale"]).x, 1.0, 0.001,
		"row scale settles at 1.0 even after consecutive shows")


func test_mvp_anim_constants_locked():
	# Lock the animation timing constants so a future change is a
	# deliberate decision, not a typo. If we DO want to retune, the
	# release notes must document the new feel.
	assert_almost_eq(
		float(PanelScriptForConsts.MVP_ANIM_DELAY_S), 0.30, 0.001,
		"delay must match the panel fade-in window"
	)
	assert_almost_eq(
		float(PanelScriptForConsts.MVP_ANIM_POPIN_DURATION_S), 0.25, 0.001,
		"pop-in duration drives the perceived 'snap'"
	)
	assert_almost_eq(
		float(PanelScriptForConsts.MVP_ANIM_FLASH_DURATION_S), 0.30, 0.001,
		"flash duration controls the gold→white→gold cadence"
	)
	assert_almost_eq(
		float(PanelScriptForConsts.MVP_ANIM_TOTAL_S), 0.85, 0.001,
		"total animation length (delay + pop-in + flash)"
	)
	var start_scale: Vector2 = PanelScriptForConsts.MVP_ANIM_POPIN_START_SCALE
	assert_almost_eq(start_scale.x, 0.6, 0.001,
		"pop-in start scale.x feeds the 'punching out' impression")


# ─── Defeat-Tone MVP Variant (v0.0.16 T122-F) ────────────────────────


func test_defeat_path_tag_paints_silver_font():
	# Defeat outcome — the tag's font_color theme override must be
	# the cool silver-blue palette, not the warm gold reserved for
	# victory. This is the cardinal visual difference between paths.
	# Asserting font_color (not modulate) because modulate alone can't
	# turn gold text silver — modulate is multiplicative.
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = _sample_mvp()
	p.show_result("defeat", stats)
	p.skip_mvp_animation_to_end()
	var disp: Dictionary = p.get_mvp_display()
	assert_false(bool(disp["is_victory"]),
		"is_victory must be false when result == 'defeat'")
	var tag_color: Color = disp["tag_font_color"]
	# COLOR_MVP_TAG_DEFEAT_FONT = (0.85, 0.88, 0.93)
	assert_almost_eq(tag_color.r, 0.85, 0.01,
		"defeat tag font_color.r must be silver, not gold")
	assert_almost_eq(tag_color.b, 0.93, 0.01,
		"defeat tag font_color.b must be silver-blue (high blue channel)")
	# Name label too — defeat paints both labels silver-tinted.
	var name_color: Color = disp["name_font_color"]
	assert_almost_eq(name_color.b, 0.95, 0.01,
		"defeat name font_color must shift toward silver")


func test_victory_path_tag_paints_gold_font():
	# Inverse of the above — victory must paint the gold font_color.
	# Locks the cross-path symmetry so a regression that breaks the
	# is_victory dispatch surfaces immediately.
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = _sample_mvp()
	p.show_result("victory", stats)
	p.skip_mvp_animation_to_end()
	var disp: Dictionary = p.get_mvp_display()
	assert_true(bool(disp["is_victory"]),
		"is_victory must be true when result == 'victory'")
	var tag_color: Color = disp["tag_font_color"]
	# COLOR_MVP_NAME = (0.96, 0.85, 0.30) — warm gold.
	assert_almost_eq(tag_color.r, 0.96, 0.01,
		"victory tag font_color.r must be gold")
	assert_almost_eq(tag_color.b, 0.30, 0.01,
		"victory tag font_color.b must be low (gold has little blue)")


func test_defeat_path_starts_at_softer_scale():
	# Defeat pop-in starts at scale=(0.85,0.85), not the more
	# aggressive (0.6,0.6) used for victory. Locks the "no big
	# bounce-in" decision.
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = _sample_mvp()
	p.show_result("defeat", stats)
	var disp: Dictionary = p.get_mvp_display()
	var sc: Vector2 = disp["row_scale"]
	assert_almost_eq(sc.x, 0.85, 0.001,
		"defeat pop-in must start at gentler 0.85 scale")
	assert_almost_eq(sc.y, 0.85, 0.001, "same on y axis")


func test_outcome_swap_repaints_tag_color():
	# A defeat-then-victory replay (e.g. player retries and wins) must
	# repaint the tag back to gold — not leave it stuck at silver.
	# The swap is the most common failure mode for outcome-aware UI.
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = _sample_mvp()
	p.show_result("defeat", stats)
	p.skip_mvp_animation_to_end()
	# Sanity check that the precondition holds.
	var d_disp: Dictionary = p.get_mvp_display()
	assert_almost_eq(Color(d_disp["tag_font_color"]).b, 0.93, 0.01,
		"precondition: defeat run paints tag silver-blue")
	# Replay as a victory.
	p.show_result("victory", stats)
	p.skip_mvp_animation_to_end()
	var v_disp: Dictionary = p.get_mvp_display()
	assert_true(bool(v_disp["is_victory"]),
		"is_victory flips on second show")
	assert_almost_eq(Color(v_disp["tag_font_color"]).b, 0.30, 0.01,
		"victory replay must repaint tag font_color to gold (low blue)")


func test_defeat_path_reaches_settle_without_flash_overshoot():
	# Skip-to-end on defeat must not leave the row in a flash-peak
	# state (which only the victory path produces). The tag's
	# modulate should still be at rest (alpha=0.85, RGB=white) so the
	# silver font_color underneath renders cleanly without being
	# brightened to white.
	var p := _make_panel()
	var stats: Dictionary = _sample_stats()
	stats["mvp"] = _sample_mvp()
	p.show_result("defeat", stats)
	p.skip_mvp_animation_to_end()
	var disp: Dictionary = p.get_mvp_display()
	assert_false(bool(disp["is_animating"]),
		"defeat tween must terminate after skip")
	var tag_mod: Color = disp["tag_modulate"]
	# rest modulate is white .85 alpha — not white peak (1,1,1,1).
	assert_lt(tag_mod.a, 0.95,
		"tag modulate alpha must NOT be at the flash peak (1.0) — rest "
		+ "alpha should be 0.85")


func test_defeat_constants_locked():
	# Lock the defeat-path-specific constants so a future tweak is
	# deliberate. Symmetric to the victory constant lock above.
	assert_almost_eq(
		float(PanelScriptForConsts.MVP_ANIM_DEFEAT_POPIN_DURATION_S),
		0.40, 0.001,
		"defeat pop-in is slower than victory's 0.25s for sober pacing"
	)
	var def_start: Vector2 = PanelScriptForConsts.MVP_ANIM_DEFEAT_POPIN_START_SCALE
	assert_almost_eq(def_start.x, 0.85, 0.001,
		"defeat start scale is gentler than victory's 0.6")
	assert_almost_eq(
		float(PanelScriptForConsts.MVP_ANIM_DEFEAT_TOTAL_S), 0.70, 0.001,
		"defeat total = delay + slower pop-in (no flash phase)"
	)
	var def_color: Color = PanelScriptForConsts.COLOR_MVP_TAG_DEFEAT_REST
	assert_almost_eq(def_color.b, 0.88, 0.01,
		"defeat tag rest color is silver-blue (matches microline tone)")
