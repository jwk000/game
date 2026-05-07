extends GutTest
##
## Unit tests for SpeedPanel (v0.0.8 T120).
##
## SpeedPanel is a 5-button UI widget (⏸ + 0.5× / 1× / 2× / 4×) that
## delegates to TimeManager and reflects state changes that come from any
## source (button click, keyboard 1-4, future controller).
##
## Tests cover:
##   - Construction creates exactly one pause + N speed buttons
##     (where N == TimeManager.ALLOWED_SPEEDS.size())
##   - Default highlight is the 1× button (index 1), pause not highlighted
##   - Pressing a speed button calls TimeManager.set_speed_index()
##   - Pressing pause calls TimeManager.toggle_pause()
##   - EventBus.battle_speed_changed updates highlight even when source is
##     external (e.g. keyboard) — UI tracks model
##   - When paused, no speed button is highlighted (pause owns the visual)
##   - Pressing a speed button while paused auto-resumes (UX choice)
##
## CAVEAT: SpeedPanel reads/writes TimeManager (autoload). before_each
## resets it; after_each cleans up the panel + resets again.

const SpeedPanelScript: GDScript = preload("res://scripts/ui/speed_panel.gd")


func before_each() -> void:
	TimeManager.reset()
	Engine.time_scale = 1.0


func after_each() -> void:
	TimeManager.reset()
	Engine.time_scale = 1.0


# ─── Helpers ─────────────────────────────────────────────────────────────────

func _make_panel() -> Control:
	var panel: Control = SpeedPanelScript.new()
	add_child_autofree(panel)
	# _ready ran inside add_child; refresh once more in case before_each
	# reset state after the panel built itself.
	panel.call("_refresh_highlight")
	return panel


# ─── Construction ────────────────────────────────────────────────────────────

func test_panel_builds_one_pause_button():
	var p: Control = _make_panel()
	assert_not_null(p.get_pause_button(),
		"pause button must exist after _ready")


func test_panel_builds_one_speed_button_per_allowed_speed():
	var p: Control = _make_panel()
	for i in range(TimeManager.ALLOWED_SPEEDS.size()):
		var b: Button = p.get_speed_button(i)
		assert_not_null(b, "speed button %d should exist" % i)
	assert_null(p.get_speed_button(99),
		"out-of-range speed button index returns null")
	assert_null(p.get_speed_button(-1),
		"negative speed button index returns null")


# ─── Default highlight ──────────────────────────────────────────────────────

func test_default_highlight_is_1x():
	var p: Control = _make_panel()
	assert_false(p.is_pause_highlighted(),
		"pause not highlighted on a fresh panel (battle starts un-paused)")
	assert_eq(p.active_speed_highlight_index(), 1,
		"1× button should be the active highlight by default")


# ─── Speed button → TimeManager ─────────────────────────────────────────────

func test_pressing_speed_button_changes_time_manager_speed():
	var p: Control = _make_panel()
	# Simulate a real button press.
	p.get_speed_button(3).pressed.emit()
	assert_eq(TimeManager.get_speed(), 4.0,
		"pressing the 4× button should set TimeManager speed to 4×")
	assert_eq(p.active_speed_highlight_index(), 3,
		"highlight should follow the new speed")


func test_pressing_speed_button_while_paused_resumes():
	var p: Control = _make_panel()
	TimeManager.pause()
	assert_true(TimeManager.is_paused())
	p.get_speed_button(2).pressed.emit()  # 2×
	assert_false(TimeManager.is_paused(),
		"speed button while paused should auto-resume (UX)")
	assert_eq(TimeManager.get_speed(), 2.0)


# ─── Pause button ───────────────────────────────────────────────────────────

func test_pressing_pause_toggles_time_manager():
	var p: Control = _make_panel()
	assert_false(TimeManager.is_paused())
	p.get_pause_button().pressed.emit()
	assert_true(TimeManager.is_paused(), "first pause press → paused")
	p.get_pause_button().pressed.emit()
	assert_false(TimeManager.is_paused(), "second pause press → resumed")


func test_pause_highlight_reflects_state():
	var p: Control = _make_panel()
	TimeManager.pause()
	assert_true(p.is_pause_highlighted(),
		"pause button should be visually highlighted while paused")
	TimeManager.resume()
	assert_false(p.is_pause_highlighted(),
		"pause button highlight clears after resume")


func test_paused_state_suppresses_speed_highlight():
	var p: Control = _make_panel()
	TimeManager.pause()
	assert_eq(p.active_speed_highlight_index(), -1,
		"no speed should be highlighted while paused (pause owns visual)")


# ─── External source (e.g. keyboard) drives UI ──────────────────────────────

func test_external_speed_change_updates_highlight():
	var p: Control = _make_panel()
	# Simulate the keyboard "1/2/3/4" key shortcut path.
	TimeManager.set_speed_index(0)  # 0.5×
	assert_eq(p.active_speed_highlight_index(), 0,
		"highlight should follow speed changes from any source, not just clicks")
	TimeManager.set_speed_index(3)  # 4×
	assert_eq(p.active_speed_highlight_index(), 3)


func test_external_pause_updates_highlight():
	var p: Control = _make_panel()
	# Simulate SPACE key path.
	TimeManager.pause()
	assert_true(p.is_pause_highlighted())


# ─── Lifecycle / disconnect ─────────────────────────────────────────────────

func test_panel_disconnects_eventbus_on_exit():
	# Build, then free, then change TimeManager state. Should not crash
	# (the EventBus signals would call _on_paused on a freed instance
	# if we forgot to disconnect).
	var p: Control = SpeedPanelScript.new()
	add_child(p)
	assert_true(EventBus.battle_paused.is_connected(p._on_paused))
	p.queue_free()
	# Wait a frame so queue_free actually runs _exit_tree.
	await get_tree().process_frame
	# After exit_tree, the connection should be gone.
	# (We can't check on the freed instance directly; instead verify the
	# signal still fires without error from other listeners.)
	TimeManager.pause()  # would crash if disconnect failed and instance freed
	TimeManager.resume()
	pass_test("no crash after panel free + signal emit")
