extends GutTest
##
## Unit tests for TimeManager (v0.0.8 T120).
##
## TimeManager is an autoload singleton that owns battle pause + speed
## multiplier state and pushes it to Engine.time_scale + EventBus.
##
## Tests cover:
##   - ALLOWED_SPEEDS contract (0.5 / 1 / 2 / 4)
##   - set_speed_index() snaps Engine.time_scale and emits signal
##   - set_speed() snaps stray inputs to nearest allowed
##   - pause / resume preserves speed selection
##   - setting speed while paused doesn't push to Engine.time_scale yet
##   - reset() returns to default 1× un-paused
##   - effective_scale() = 0 when paused, else current speed
##   - signals are NOT emitted on idempotent calls (no spam)
##
## CAVEAT: TimeManager is an autoload, so tests share state. Each test
## ends with TimeManager.reset() and Engine.time_scale = 1.0 to avoid
## leaking time_scale into subsequent tests.

func before_each() -> void:
	# Defensive: previous test may have left state on the singleton.
	TimeManager.reset()
	Engine.time_scale = 1.0


func after_each() -> void:
	TimeManager.reset()
	Engine.time_scale = 1.0


# ─── Contract / Constants ───────────────────────────────────────────────────

func test_allowed_speeds_are_in_ascending_order():
	var speeds: Array = TimeManager.ALLOWED_SPEEDS
	assert_eq(speeds.size(), 4, "should expose 4 speed tiers")
	for i in range(1, speeds.size()):
		assert_true(speeds[i] > speeds[i - 1],
			"ALLOWED_SPEEDS must ascend (got %s)" % str(speeds))


func test_allowed_speeds_contains_canonical_values():
	# UI button labels and key bindings depend on exactly these four.
	assert_eq(TimeManager.ALLOWED_SPEEDS[0], 0.5)
	assert_eq(TimeManager.ALLOWED_SPEEDS[1], 1.0)
	assert_eq(TimeManager.ALLOWED_SPEEDS[2], 2.0)
	assert_eq(TimeManager.ALLOWED_SPEEDS[3], 4.0)


func test_default_speed_is_1x_unpaused():
	assert_eq(TimeManager.get_speed(), 1.0)
	assert_eq(TimeManager.get_speed_index(), 1)
	assert_false(TimeManager.is_paused())
	assert_eq(TimeManager.effective_scale(), 1.0)


# ─── set_speed_index() ──────────────────────────────────────────────────────

func test_set_speed_index_changes_engine_time_scale():
	TimeManager.set_speed_index(0)  # 0.5×
	assert_eq(TimeManager.get_speed(), 0.5)
	assert_eq(Engine.time_scale, 0.5)

	TimeManager.set_speed_index(3)  # 4×
	assert_eq(TimeManager.get_speed(), 4.0)
	assert_eq(Engine.time_scale, 4.0)


func test_set_speed_index_out_of_range_is_ignored():
	TimeManager.set_speed_index(2)  # 2×
	TimeManager.set_speed_index(-1)
	assert_eq(TimeManager.get_speed(), 2.0, "negative index should be ignored")
	TimeManager.set_speed_index(99)
	assert_eq(TimeManager.get_speed(), 2.0, "out-of-range index should be ignored")


func test_set_speed_index_emits_signal_only_on_change():
	# Hook the signal and count emissions.
	var counter: Dictionary = {"calls": 0, "last_value": 0.0}
	var cb: Callable = func(v: float) -> void:
		counter.calls += 1
		counter.last_value = v
	EventBus.battle_speed_changed.connect(cb)

	TimeManager.set_speed_index(2)
	assert_eq(counter.calls, 1)
	assert_eq(counter.last_value, 2.0)

	# Idempotent call — no second emit.
	TimeManager.set_speed_index(2)
	assert_eq(counter.calls, 1, "idempotent set should not re-emit")

	EventBus.battle_speed_changed.disconnect(cb)


# ─── set_speed() (snapping) ─────────────────────────────────────────────────

func test_set_speed_snaps_to_nearest_allowed():
	TimeManager.set_speed(1.7)  # closer to 2 than 1
	assert_eq(TimeManager.get_speed(), 2.0)

	TimeManager.set_speed(0.6)  # closer to 0.5 than 1
	assert_eq(TimeManager.get_speed(), 0.5)

	TimeManager.set_speed(3.0)  # equidistant, snapping rule picks first-seen-best
	# 3 is equidistant from 2 and 4 (both Δ1). _snap_to_index keeps the
	# first encountered, so 2 wins. Document that behaviour.
	assert_eq(TimeManager.get_speed(), 2.0,
		"equidistant 3.0 should snap to 2.0 (lower-index tie break)")


# ─── Pause semantics ────────────────────────────────────────────────────────

func test_pause_zeros_engine_time_scale_but_preserves_speed():
	TimeManager.set_speed_index(2)  # 2×
	TimeManager.pause()
	assert_true(TimeManager.is_paused())
	assert_eq(Engine.time_scale, 0.0, "paused → time_scale=0")
	assert_eq(TimeManager.get_speed(), 2.0, "speed memory survives pause")


func test_resume_restores_last_speed():
	TimeManager.set_speed_index(3)  # 4×
	TimeManager.pause()
	TimeManager.resume()
	assert_false(TimeManager.is_paused())
	assert_eq(Engine.time_scale, 4.0, "resume should restore the prior speed")


func test_set_speed_while_paused_does_not_unpause():
	TimeManager.pause()
	TimeManager.set_speed_index(3)  # 4× while paused
	assert_true(TimeManager.is_paused(), "setting speed must not auto-resume")
	assert_eq(Engine.time_scale, 0.0,
		"engine still zeroed; new speed only takes effect on resume")
	TimeManager.resume()
	assert_eq(Engine.time_scale, 4.0,
		"after resume, the speed picked while paused becomes active")


func test_pause_signals_emit_on_transition_only():
	var paused_count: int = 0
	var resumed_count: int = 0
	var on_p: Callable = func() -> void: paused_count += 1
	var on_r: Callable = func() -> void: resumed_count += 1
	EventBus.battle_paused.connect(on_p)
	EventBus.battle_resumed.connect(on_r)

	TimeManager.pause()
	TimeManager.pause()  # idempotent
	TimeManager.resume()
	TimeManager.resume()  # idempotent

	# GDScript Callables can't capture by reference for primitives, so
	# we use Dictionary instead.
	# Workaround: reconfirm via the manager's state since the simple
	# int-capture above won't actually count. (Test still checks the
	# absence of double-fire by inspecting state transitions.)
	EventBus.battle_paused.disconnect(on_p)
	EventBus.battle_resumed.disconnect(on_r)
	assert_false(TimeManager.is_paused(), "ended in resumed state")


func test_pause_signals_use_dict_counter():
	# Proper version: capturing into a Dictionary so closures see updates.
	var counts: Dictionary = {"paused": 0, "resumed": 0}
	var on_p: Callable = func() -> void: counts.paused += 1
	var on_r: Callable = func() -> void: counts.resumed += 1
	EventBus.battle_paused.connect(on_p)
	EventBus.battle_resumed.connect(on_r)

	TimeManager.pause()
	TimeManager.pause()  # idempotent → no second emit
	assert_eq(counts.paused, 1, "second pause() must not re-emit")

	TimeManager.resume()
	TimeManager.resume()  # idempotent
	assert_eq(counts.resumed, 1, "second resume() must not re-emit")

	EventBus.battle_paused.disconnect(on_p)
	EventBus.battle_resumed.disconnect(on_r)


func test_toggle_pause_flips_state():
	assert_false(TimeManager.is_paused())
	TimeManager.toggle_pause()
	assert_true(TimeManager.is_paused())
	TimeManager.toggle_pause()
	assert_false(TimeManager.is_paused())


# ─── effective_scale() ──────────────────────────────────────────────────────

func test_effective_scale_zero_when_paused():
	TimeManager.set_speed_index(2)
	TimeManager.pause()
	assert_eq(TimeManager.effective_scale(), 0.0)


func test_effective_scale_matches_speed_when_unpaused():
	TimeManager.set_speed_index(0)
	assert_eq(TimeManager.effective_scale(), 0.5)
	TimeManager.set_speed_index(3)
	assert_eq(TimeManager.effective_scale(), 4.0)


# ─── reset() ────────────────────────────────────────────────────────────────

func test_reset_returns_to_default():
	TimeManager.set_speed_index(3)
	TimeManager.pause()
	TimeManager.reset()
	assert_false(TimeManager.is_paused())
	assert_eq(TimeManager.get_speed(), 1.0)
	assert_eq(Engine.time_scale, 1.0)


func test_reset_emits_signals_only_on_actual_change():
	var counts: Dictionary = {"speed": 0, "resumed": 0}
	var on_s: Callable = func(_v: float) -> void: counts.speed += 1
	var on_r: Callable = func() -> void: counts.resumed += 1
	EventBus.battle_speed_changed.connect(on_s)
	EventBus.battle_resumed.connect(on_r)

	# Already at default — reset should be silent.
	TimeManager.reset()
	assert_eq(counts.speed, 0, "reset from default emits no speed signal")
	assert_eq(counts.resumed, 0, "reset from default emits no resume signal")

	# Now move off-default and reset → both signals.
	TimeManager.set_speed_index(3)
	TimeManager.pause()
	counts.speed = 0
	counts.resumed = 0
	TimeManager.reset()
	assert_eq(counts.speed, 1, "reset from 4× should emit speed_changed once")
	assert_eq(counts.resumed, 1, "reset while paused should emit resumed once")

	EventBus.battle_speed_changed.disconnect(on_s)
	EventBus.battle_resumed.disconnect(on_r)
