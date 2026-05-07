extends GutTest
##
## Unit tests for UnitInfoPanel (v0.0.8 T120).
##
## UnitInfoPanel listens to EventBus.unit_selected / .unit_deselected /
## .unit_died and reads UnitBase fields (data, faction, current_hp,
## current_mp) to render a stats card. Tests cover:
##   - Construction does NOT show the panel until a unit is selected
##   - unit_selected populates name + HP + MP correctly
##   - unit_deselected hides the panel
##   - unit_died on the displayed unit auto-clears the panel
##   - HP refresh tracks current_hp changes (dynamic refresh)
##   - MP row is hidden for units with max_mp == 0
##
## Uses FakeUnit (tests/unit/helpers/fake_unit.gd) which provides
## the duck-typed surface (data / faction / current_hp / current_mp)
## the panel needs.

const UnitInfoPanelScript: GDScript = preload("res://scripts/ui/unit_info_panel.gd")
const FakeUnitScript: GDScript = preload("res://tests/unit/helpers/fake_unit.gd")


# ─── Helpers ─────────────────────────────────────────────────────────────────

func _make_panel() -> Control:
	var p: Control = UnitInfoPanelScript.new()
	add_child_autofree(p)
	return p


func _make_unit(max_hp: int = 200, max_mp: int = 0) -> Node:
	var u: Node = FakeUnitScript.new()
	var d: UnitData = UnitData.new()
	d.unit_id = &"h5_silver_knight"
	d.display_name = "Silver Knight"
	d.race = 1  # HUMAN
	d.role = 4  # ELITE_HEAVY
	d.max_hp = max_hp
	d.max_mp = max_mp
	d.base_damage = 23
	d.attack_range = 1
	d.armor_type = 2     # HEAVY
	d.armor_value = 4
	d.move_speed = 270
	u.data = d
	u.faction = 1  # FRIENDLY
	add_child_autofree(u)
	return u


# ─── Initial state ──────────────────────────────────────────────────────────

func test_panel_starts_hidden():
	var p: Control = _make_panel()
	assert_false(p.visible,
		"panel should not be visible until a unit is selected")
	assert_null(p.get_current_unit())


# ─── Selection populates fields ─────────────────────────────────────────────

func test_unit_selected_populates_name_and_hp():
	var p: Control = _make_panel()
	var u: Node = _make_unit(200)
	EventBus.unit_selected.emit(u)
	# Allow Tween fade to start (we don't assert on alpha though).
	await get_tree().process_frame
	assert_true(p.visible, "panel becomes visible after unit_selected")
	assert_eq(p.get_current_unit(), u)
	# Name label ought to contain the display_name.
	assert_string_contains(p.get_displayed_name(), "Silver Knight")
	# HP text ought to read "HP <cur> / <max>".
	assert_string_contains(p.get_displayed_hp_text(), "200")


func test_mp_row_hidden_when_max_mp_zero():
	var p: Control = _make_panel()
	var u: Node = _make_unit(200, 0)
	EventBus.unit_selected.emit(u)
	await get_tree().process_frame
	assert_false(p.is_mp_row_visible(),
		"MP row should be hidden for units with max_mp = 0")


func test_mp_row_shown_when_max_mp_positive():
	var p: Control = _make_panel()
	var u: Node = _make_unit(200, 100)
	u.current_mp = 75
	EventBus.unit_selected.emit(u)
	await get_tree().process_frame
	assert_true(p.is_mp_row_visible(),
		"MP row should be shown when max_mp > 0")
	assert_string_contains(p.get_displayed_mp_text(), "75")
	assert_string_contains(p.get_displayed_mp_text(), "100")


# ─── Deselect / die hides ───────────────────────────────────────────────────

func test_unit_deselected_clears_current():
	var p: Control = _make_panel()
	var u: Node = _make_unit()
	EventBus.unit_selected.emit(u)
	await get_tree().process_frame
	EventBus.unit_deselected.emit()
	# Wait for the fade tween to finish.
	await get_tree().create_timer(0.20).timeout
	assert_null(p.get_current_unit())
	assert_false(p.visible, "panel hidden after deselect")


func test_unit_died_clears_displayed_unit():
	var p: Control = _make_panel()
	var u: Node = _make_unit()
	EventBus.unit_selected.emit(u)
	await get_tree().process_frame
	EventBus.unit_died.emit(u, null)
	await get_tree().create_timer(0.20).timeout
	assert_null(p.get_current_unit(),
		"showing the corpse's stale stats is bad UX; auto-clear")


func test_unit_died_for_other_unit_keeps_selection():
	var p: Control = _make_panel()
	var displayed: Node = _make_unit()
	var other: Node = _make_unit()
	EventBus.unit_selected.emit(displayed)
	await get_tree().process_frame
	EventBus.unit_died.emit(other, null)
	assert_eq(p.get_current_unit(), displayed,
		"another unit dying should not clear the selection")


# ─── Dynamic HP refresh ─────────────────────────────────────────────────────

func test_hp_text_updates_when_current_hp_changes():
	var p: Control = _make_panel()
	var u: Node = _make_unit(200)
	u.current_hp = 200
	EventBus.unit_selected.emit(u)
	await get_tree().process_frame
	# Initial text should mention 200 / 200.
	assert_string_contains(p.get_displayed_hp_text(), "200")

	# Damage the unit; force the panel's dynamic refresh.
	u.current_hp = 80
	p.call("_refresh_dynamic")
	assert_string_contains(p.get_displayed_hp_text(), "80")
	assert_string_contains(p.get_displayed_hp_text(), "200")


# ─── Lifecycle / disconnect ─────────────────────────────────────────────────

func test_panel_disconnects_on_exit():
	var p: Control = UnitInfoPanelScript.new()
	add_child(p)
	assert_true(EventBus.unit_selected.is_connected(p._on_unit_selected))
	p.queue_free()
	await get_tree().process_frame
	# Emit a stray selected without a panel — should not crash.
	var u: Node = _make_unit()
	EventBus.unit_selected.emit(u)
	# And clean up.
	EventBus.unit_deselected.emit()
	pass_test("no crash after panel free + selection emit")
