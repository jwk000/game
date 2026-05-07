extends GutTest
##
## Unit tests for UnitSelector (v0.0.8 T120).
##
## UnitSelector translates clicks (mouse / touch) into selection events
## broadcast on EventBus.unit_selected / .unit_deselected. Tests focus on:
##   - find_unit_at_world() picks the closest live unit within radius
##   - selecting and deselecting emits the correct EventBus signal exactly once
##   - selecting the same unit twice doesn't double-emit
##   - invalid unit refs are rejected
##   - exit_tree clears any selection
##
## We don't test the screen-to-world transform with a live viewport
## (headless GUT has no viewport stack); instead we test the world-space
## hit-test directly via find_unit_at_world() and the programmatic
## select() entry point.

const UnitSelectorScript: GDScript = preload("res://scripts/battle/unit_selector.gd")


# ─── Test doubles ────────────────────────────────────────────────────────────

# A minimal stand-in for BattleScene: owns an array of pseudo-units and
# exposes them via the get_all_live_units() interface UnitSelector relies
# on. Avoids spinning up a full BattleScene for selector tests.
class FakeBattleScene extends Node:
	var live_units: Array = []

	func get_all_live_units() -> Array:
		return live_units


# A minimal pseudo-unit. UnitSelector only reads .global_position and
# is_instance_valid — no need to instantiate UnitBase + UnitData.
# Named SelectorTestUnit (not FakeUnit) to avoid colliding with the
# global class_name FakeUnit in tests/unit/helpers/fake_unit.gd.
class SelectorTestUnit extends Node2D:
	pass


# ─── Helpers ────────────────────────────────────────────────────────────────

func _make_selector(units_at: Array = []) -> Dictionary:
	var scene: FakeBattleScene = FakeBattleScene.new()
	add_child_autofree(scene)
	for pos in units_at:
		var u: SelectorTestUnit = SelectorTestUnit.new()
		u.global_position = pos
		scene.add_child(u)
		scene.live_units.append(u)
	var selector: Node = UnitSelectorScript.new()
	selector.battle_scene = scene
	# camera left null — find_unit_at_world doesn't need it.
	scene.add_child(selector)
	return {"scene": scene, "selector": selector, "units": scene.live_units.duplicate()}


# ─── find_unit_at_world ─────────────────────────────────────────────────────

func test_find_unit_returns_null_when_no_units():
	var d: Dictionary = _make_selector([])
	var hit: Node = d.selector.find_unit_at_world(Vector2.ZERO)
	assert_null(hit, "no units → no hit")


func test_find_unit_hits_unit_within_radius():
	var d: Dictionary = _make_selector([Vector2(100, 100)])
	# Default select_radius_world_px = 48
	var hit: Node = d.selector.find_unit_at_world(Vector2(120, 100))
	assert_eq(hit, d.units[0], "click within radius should hit the unit")


func test_find_unit_misses_unit_outside_radius():
	var d: Dictionary = _make_selector([Vector2(100, 100)])
	# 60 px away > 48 px radius
	var hit: Node = d.selector.find_unit_at_world(Vector2(160, 100))
	assert_null(hit, "click outside select_radius_world_px should miss")


func test_find_unit_picks_closest_when_multiple_in_range():
	var d: Dictionary = _make_selector([
		Vector2(100, 100),  # 30 px from (130,100)
		Vector2(140, 100),  # 10 px from (130,100) ← winner
	])
	var hit: Node = d.selector.find_unit_at_world(Vector2(130, 100))
	assert_eq(hit, d.units[1], "closest unit wins when multiple in range")


func test_find_unit_skips_freed_refs():
	var d: Dictionary = _make_selector([Vector2(100, 100), Vector2(140, 100)])
	# Free first unit and leave the dangling ref in live_units to mimic
	# a stale BattleScene cache (not strictly possible but defensive).
	d.units[0].queue_free()
	await get_tree().process_frame
	var hit: Node = d.selector.find_unit_at_world(Vector2(135, 100))
	assert_eq(hit, d.units[1],
		"freed refs in live_units must not be returned")


# ─── select() / deselect() programmatic API ─────────────────────────────────

func test_select_emits_unit_selected_once():
	var d: Dictionary = _make_selector([Vector2(0, 0)])
	var counts: Dictionary = {"selected": 0, "deselected": 0, "last": null}
	var on_sel: Callable = func(u: Node) -> void:
		counts.selected += 1
		counts.last = u
	var on_des: Callable = func() -> void: counts.deselected += 1
	EventBus.unit_selected.connect(on_sel)
	EventBus.unit_deselected.connect(on_des)

	d.selector.select(d.units[0])
	assert_eq(counts.selected, 1, "first select emits once")
	assert_eq(counts.last, d.units[0], "signal carries the selected unit")

	# Idempotent — selecting same unit again emits nothing
	d.selector.select(d.units[0])
	assert_eq(counts.selected, 1, "re-selecting same unit must not re-emit")

	EventBus.unit_selected.disconnect(on_sel)
	EventBus.unit_deselected.disconnect(on_des)


func test_select_null_emits_deselected():
	var d: Dictionary = _make_selector([Vector2(0, 0)])
	var counts: Dictionary = {"deselected": 0}
	var on_des: Callable = func() -> void: counts.deselected += 1
	EventBus.unit_deselected.connect(on_des)

	d.selector.select(d.units[0])
	d.selector.select(null)
	assert_eq(counts.deselected, 1, "select(null) emits deselected")
	assert_null(d.selector.get_selection())

	# And idempotent — null when already deselected emits nothing more
	d.selector.select(null)
	assert_eq(counts.deselected, 1, "null when no selection must not re-emit")

	EventBus.unit_deselected.disconnect(on_des)


func test_deselect_method():
	var d: Dictionary = _make_selector([Vector2(0, 0)])
	d.selector.select(d.units[0])
	assert_eq(d.selector.get_selection(), d.units[0])
	d.selector.deselect()
	assert_null(d.selector.get_selection())


func test_get_selection_returns_null_after_unit_freed():
	var d: Dictionary = _make_selector([Vector2(0, 0)])
	d.selector.select(d.units[0])
	d.units[0].queue_free()
	await get_tree().process_frame
	assert_null(d.selector.get_selection(),
		"selection auto-clears when target unit is freed")


# ─── Switching selection ────────────────────────────────────────────────────

func test_select_different_unit_changes_selection():
	var d: Dictionary = _make_selector([Vector2(0, 0), Vector2(100, 0)])
	var counts: Dictionary = {"selected": 0, "deselected": 0}
	var on_sel: Callable = func(_u: Node) -> void: counts.selected += 1
	var on_des: Callable = func() -> void: counts.deselected += 1
	EventBus.unit_selected.connect(on_sel)
	EventBus.unit_deselected.connect(on_des)

	d.selector.select(d.units[0])
	d.selector.select(d.units[1])

	# Switching selection should emit unit_selected twice (once per
	# distinct target). We don't currently fire unit_deselected between
	# them — selection is "single-slot replace". Document that here.
	assert_eq(counts.selected, 2, "2 distinct selects → 2 unit_selected emits")
	assert_eq(counts.deselected, 0, "switching directly does NOT emit deselect")
	assert_eq(d.selector.get_selection(), d.units[1])

	EventBus.unit_selected.disconnect(on_sel)
	EventBus.unit_deselected.disconnect(on_des)
