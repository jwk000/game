extends Node
##
## Audio Manager (Autoload singleton).
##
## Centralizes BGM crossfade and SFX playback through 3 buses (BGM / SFX / Voice).
##
## v1.0 MVP behavior:
##   - All audio files are silent placeholders during M0-M4 (see
##     `docs/audio-prompt-list.md`).
##   - Replace placeholders in M5 with real audio generated via
##     https://aivoice.happyelements.com/audio-create.
##
## Usage:
##   AudioManager.play_bgm("res://audio/bgm/bgm_main_menu.ogg")
##   AudioManager.play_sfx("res://audio/sfx/sfx_ui_001_click.wav")

const BUS_MASTER: int = 0
const BUS_BGM: int = 1
const BUS_SFX: int = 2
const BUS_VOICE: int = 3

const BGM_FADE_DURATION: float = 1.5
const MAX_CONCURRENT_SFX: int = 16

var _bgm_player_a: AudioStreamPlayer
var _bgm_player_b: AudioStreamPlayer
var _active_bgm_player: AudioStreamPlayer
var _current_bgm_path: String = ""

var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_pool_index: int = 0


func _ready() -> void:
	# BGM: 2-player crossfade
	_bgm_player_a = AudioStreamPlayer.new()
	_bgm_player_a.bus = "BGM"
	_bgm_player_a.name = "BGMPlayerA"
	add_child(_bgm_player_a)

	_bgm_player_b = AudioStreamPlayer.new()
	_bgm_player_b.bus = "BGM"
	_bgm_player_b.name = "BGMPlayerB"
	add_child(_bgm_player_b)

	_active_bgm_player = _bgm_player_a

	# SFX pool
	for i in MAX_CONCURRENT_SFX:
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.bus = "SFX"
		p.name = "SFXPlayer%d" % i
		add_child(p)
		_sfx_pool.append(p)

	# Apply saved volume settings
	_apply_volume_settings()
	print("[AudioManager] Initialized: 2 BGM players + %d SFX players" % MAX_CONCURRENT_SFX)


func _apply_volume_settings() -> void:
	var settings: Dictionary = GameState.settings
	set_bus_volume("Master", settings.get("master_volume", 1.0))
	set_bus_volume("BGM", settings.get("bgm_volume", 0.7))
	set_bus_volume("SFX", settings.get("sfx_volume", 0.9))
	set_bus_volume("Voice", settings.get("voice_volume", 0.8))


func set_bus_volume(bus_name: String, linear: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx == -1:
		push_warning("[AudioManager] Unknown bus: %s" % bus_name)
		return
	# Clamp 0..1, convert to dB
	linear = clampf(linear, 0.0, 1.0)
	var db: float = -80.0 if linear <= 0.001 else linear_to_db(linear)
	AudioServer.set_bus_volume_db(idx, db)


# ─── BGM ─────────────────────────────────────────────────────────────────────

func play_bgm(path: String, loop: bool = true) -> void:
	if path == _current_bgm_path:
		return
	if not ResourceLoader.exists(path):
		push_warning("[AudioManager] BGM not found: %s (using silent fallback)" % path)
		return
	var stream: AudioStream = load(path) as AudioStream
	if stream == null:
		push_error("[AudioManager] Failed to load BGM: %s" % path)
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = loop

	# Crossfade
	var next_player: AudioStreamPlayer = _bgm_player_b if _active_bgm_player == _bgm_player_a else _bgm_player_a
	next_player.stream = stream
	next_player.volume_db = -80.0
	next_player.play()

	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(next_player, "volume_db", 0.0, BGM_FADE_DURATION)
	tween.tween_property(_active_bgm_player, "volume_db", -80.0, BGM_FADE_DURATION)
	tween.chain().tween_callback(_active_bgm_player.stop)

	_active_bgm_player = next_player
	_current_bgm_path = path
	print("[AudioManager] BGM -> %s" % path)


func stop_bgm() -> void:
	_bgm_player_a.stop()
	_bgm_player_b.stop()
	_current_bgm_path = ""


# ─── SFX ─────────────────────────────────────────────────────────────────────

func play_sfx(path: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if not ResourceLoader.exists(path):
		# Silent fail - SFX missing is non-critical during dev
		return
	var stream: AudioStream = load(path) as AudioStream
	if stream == null:
		return
	var player: AudioStreamPlayer = _sfx_pool[_sfx_pool_index]
	_sfx_pool_index = (_sfx_pool_index + 1) % MAX_CONCURRENT_SFX
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()


func stop_all_sfx() -> void:
	for p: AudioStreamPlayer in _sfx_pool:
		p.stop()
