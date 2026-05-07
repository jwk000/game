extends Node
class_name CameraShake
## v0.0.7 T113-A: Camera screen-shake driver.
##
## Drives a Camera2D's `offset` with a damped pseudo-random oscillation,
## composing additively with whatever is writing the camera's `position`
## (e.g. BattleScene._process hero-follow). Multiple shakes overlap by
## taking the max of remaining trauma — the idea is "the strongest shake
## currently in flight wins" rather than additively accumulating, which
## avoids one big hit + a stream of tiny hits looking exactly the same as
## the big hit alone.
##
## Usage:
##   var shake := CameraShake.new()
##   shake.camera = $Camera2D
##   add_child(shake)
##   ...
##   shake.kick(amplitude_px=8.0, duration_s=0.25)
##
## Trauma model (Jonathan Cooper / GDC):
##   trauma in [0, 1]; offset = amplitude * trauma^2 * noise(t)
##   trauma decays linearly toward 0 at `decay_per_sec` per second.
##   Squaring trauma makes a 50%-trauma shake feel ~25% as intense as
##   100% — small hits feel small, big hits feel huge.
##
## Designed to sit as a child of the Camera2D (so it dies with the scene)
## but it works equally fine anywhere as long as `camera` is assigned.

## The Camera2D this shaker drives. Must be assigned before _process runs.
var camera: Camera2D = null

## Maximum offset in pixels at trauma == 1.0.
@export var max_amplitude_px: float = 12.0

## Trauma decay rate per second. Default 1.5 → a kick of trauma=1.0 fully
## decays in ~0.67 s.
@export var decay_per_sec: float = 1.5

## Frequency of the underlying noise (cycles per second). Higher = sharper,
## more "snappy" shake; lower = woozier.
@export var noise_frequency_hz: float = 28.0

# Internal state
var _trauma: float = 0.0
var _time_accum: float = 0.0
var _rng := RandomNumberGenerator.new()
var _noise_seed_x: float = 0.0
var _noise_seed_y: float = 0.0


func _ready() -> void:
	_rng.randomize()
	_noise_seed_x = _rng.randf() * 1000.0
	_noise_seed_y = _rng.randf() * 1000.0
	# Run during pause (so a "boom" finishes shaking even if the scene
	# pauses for the result overlay)? For now no — battle pause should
	# freeze visuals too. Caller can flip this if needed.
	process_mode = Node.PROCESS_MODE_INHERIT


## Add a shake event. Calls compose by taking the max of remaining trauma
## (so spam-clicking small shakes doesn't snowball into a Michael-Bay
## earthquake).
##
## intensity ∈ [0,1] — 0.2 micro-tap (basic ranged hit), 0.4 melee thump,
##                     0.7 splash impact, 1.0 hero ult.
func kick(intensity: float) -> void:
	intensity = clampf(intensity, 0.0, 1.0)
	if intensity > _trauma:
		_trauma = intensity


## Snap trauma to zero (e.g. when scene transitions). Camera offset is
## restored to (0,0) on the next _process tick.
func clear() -> void:
	_trauma = 0.0


## Read-only — useful for tests / debug HUD.
func current_trauma() -> float:
	return _trauma


func _process(delta: float) -> void:
	if camera == null or not is_instance_valid(camera):
		return

	if _trauma <= 0.0:
		# Park the offset back at zero exactly once per "shake cycle" to
		# avoid drift and to play nicely with any other code that wants
		# to read camera.offset.
		if camera.offset != Vector2.ZERO:
			camera.offset = Vector2.ZERO
		return

	_time_accum += delta

	# trauma^2 → low-trauma shakes are very small, high-trauma are big.
	var shake_strength: float = _trauma * _trauma
	var t: float = _time_accum * noise_frequency_hz
	# sin/cos with offset seeds — cheap, deterministic per-shake noise.
	# Not real Perlin but the human eye won't tell at 28 Hz.
	var nx: float = sin(t + _noise_seed_x) + 0.5 * sin(t * 2.13 + _noise_seed_x * 1.7)
	var ny: float = cos(t + _noise_seed_y) + 0.5 * cos(t * 1.87 + _noise_seed_y * 2.3)
	# /1.5 so peak ~1.0 (sin + 0.5*sin amplitude bound).
	nx /= 1.5
	ny /= 1.5
	camera.offset = Vector2(
		nx * shake_strength * max_amplitude_px,
		ny * shake_strength * max_amplitude_px
	)

	# Decay AFTER applying so the very first frame of a kick is at full
	# strength (otherwise tiny taps would barely register).
	_trauma = maxf(0.0, _trauma - decay_per_sec * delta)
