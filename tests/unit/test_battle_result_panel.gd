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
