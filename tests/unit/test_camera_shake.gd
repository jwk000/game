extends GutTest
##
## Unit tests for CameraShake (v0.0.7 T113-A).
##
## CameraShake drives a Camera2D's `offset` based on accumulated trauma.
## Tests cover:
##   - kick() raises trauma using max-of-trauma semantics (no additive snowball)
##   - clear() snaps trauma back to zero
##   - intensity is clamped to [0, 1]
##   - _process(dt) decays trauma toward zero and writes Camera2D.offset
##   - When trauma is zero the offset is parked at (0,0) once and not touched after
##
## We don't test the exact offset value (depends on noise seed); we test
## the invariants: bounded magnitude, decay, parking behavior.

const CameraShakeScript: GDScript = preload("res://scripts/battle/camera_shake.gd")


func _make_pair() -> Array:
	# Returns [camera, shake] with shake.camera wired and both added to scene.
	var cam: Camera2D = Camera2D.new()
	add_child_autofree(cam)
	var shake: Node = CameraShakeScript.new()
	shake.camera = cam
	cam.add_child(shake)
	# Override defaults for test determinism — narrower amplitude makes
	# bounds asserts more obvious if violated.
	shake.max_amplitude_px = 10.0
	shake.decay_per_sec = 1.0
	return [cam, shake]


# ─── kick() trauma semantics ────────────────────────────────────────────────

func test_kick_raises_trauma_to_intensity():
	var pair: Array = _make_pair()
	var shake: Node = pair[1]
	shake.kick(0.5)
	assert_almost_eq(shake.current_trauma(), 0.5, 0.001,
		"single kick should set trauma to its intensity")


func test_kick_max_of_trauma_no_additive_snowball():
	var pair: Array = _make_pair()
	var shake: Node = pair[1]
	# Spam 10 small kicks — should NOT accumulate to 1.0.
	for i in range(10):
		shake.kick(0.1)
	assert_almost_eq(shake.current_trauma(), 0.1, 0.001,
		"ten kicks of 0.1 should stay at 0.1, not stack to 1.0")


func test_kick_uses_max_when_bigger():
	var pair: Array = _make_pair()
	var shake: Node = pair[1]
	shake.kick(0.3)
	shake.kick(0.7)
	assert_almost_eq(shake.current_trauma(), 0.7, 0.001,
		"larger kick should overwrite the smaller in-flight trauma")


func test_kick_does_not_lower_trauma():
	var pair: Array = _make_pair()
	var shake: Node = pair[1]
	shake.kick(0.7)
	shake.kick(0.2)
	assert_almost_eq(shake.current_trauma(), 0.7, 0.001,
		"smaller kick must not pull trauma DOWN — that'd kill long shakes")


func test_kick_clamps_intensity():
	var pair: Array = _make_pair()
	var shake: Node = pair[1]
	shake.kick(2.5)
	assert_almost_eq(shake.current_trauma(), 1.0, 0.001,
		"intensity > 1 should clamp to 1.0")
	shake.clear()
	shake.kick(-0.5)
	assert_almost_eq(shake.current_trauma(), 0.0, 0.001,
		"intensity < 0 should clamp to 0 (no shake)")


func test_clear_snaps_trauma_to_zero():
	var pair: Array = _make_pair()
	var shake: Node = pair[1]
	shake.kick(0.8)
	shake.clear()
	assert_almost_eq(shake.current_trauma(), 0.0, 0.001,
		"clear() must zero trauma immediately")


# ─── _process decay + offset writing ────────────────────────────────────────

func test_process_decays_trauma():
	var pair: Array = _make_pair()
	var shake: Node = pair[1]
	# decay_per_sec = 1.0, so 0.5s of dt should drop trauma by ~0.5.
	shake.kick(1.0)
	shake._process(0.5)
	assert_almost_eq(shake.current_trauma(), 0.5, 0.05,
		"trauma should decay linearly with dt × decay_per_sec")


func test_process_decay_floors_at_zero():
	var pair: Array = _make_pair()
	var shake: Node = pair[1]
	shake.kick(0.2)
	# Big dt — would underflow without the maxf(0, ...) clamp.
	shake._process(10.0)
	assert_eq(shake.current_trauma(), 0.0,
		"decay must clamp at 0, not go negative")


func test_process_writes_offset_within_amplitude_bounds():
	var pair: Array = _make_pair()
	var cam: Camera2D = pair[0]
	var shake: Node = pair[1]
	shake.max_amplitude_px = 10.0
	shake.kick(1.0)
	# Tick a few times — sample the resulting offsets, all must be inside
	# the amplitude box because at trauma=1, shake_strength=trauma^2=1, and
	# the noise function is bounded at ~1.
	for i in range(5):
		shake._process(0.01)
		assert_true(absf(cam.offset.x) <= shake.max_amplitude_px + 0.01,
			"offset.x %f exceeded amplitude %f" % [cam.offset.x, shake.max_amplitude_px])
		assert_true(absf(cam.offset.y) <= shake.max_amplitude_px + 0.01,
			"offset.y %f exceeded amplitude %f" % [cam.offset.y, shake.max_amplitude_px])


func test_process_parks_offset_at_zero_when_trauma_done():
	var pair: Array = _make_pair()
	var cam: Camera2D = pair[0]
	var shake: Node = pair[1]
	shake.kick(0.1)
	# Tick once to get a non-zero offset.
	shake._process(0.01)
	# Drain trauma fully.
	shake._process(10.0)
	# One more tick should park offset at (0,0).
	shake._process(0.01)
	assert_eq(cam.offset, Vector2.ZERO,
		"once trauma is zero, offset must be parked at (0,0)")


func test_process_safe_when_camera_null():
	# When the shake's camera ref is nulled out (or never set), _process
	# must bail cleanly instead of crashing on a null deref.
	var shake: Node = CameraShakeScript.new()
	add_child_autofree(shake)
	shake.camera = null
	shake.kick(0.5)
	# Should not crash.
	shake._process(0.01)
	pass_test("survived null camera without crashing")


# ─── trauma squaring (perceptual ramp) ──────────────────────────────────────

func test_low_trauma_yields_small_offset_due_to_squaring():
	# trauma=0.2 → shake_strength = 0.04 → max ~0.4 px at amplitude 10.
	# trauma=1.0 → shake_strength = 1.0  → max ~10 px.
	# Ratio in offset magnitude should be ~25x, not 5x (linear).
	var pair: Array = _make_pair()
	var cam: Camera2D = pair[0]
	var shake: Node = pair[1]
	shake.max_amplitude_px = 100.0  # bigger so we get measurable diff
	shake.kick(0.2)
	shake._process(0.001)  # tiny dt — don't decay
	var small_off: float = cam.offset.length()
	shake.clear()
	cam.offset = Vector2.ZERO
	shake.kick(1.0)
	shake._process(0.001)
	var big_off: float = cam.offset.length()
	# Allow for noise variance — just check big is at least 5× small
	# (true squaring would give ~25×; even noisy, we should never see big < 5× small).
	assert_true(big_off > small_off * 5.0,
		"trauma^2 should make 1.0 trauma >>5× as intense as 0.2 trauma; got big=%f small=%f" % [big_off, small_off])
