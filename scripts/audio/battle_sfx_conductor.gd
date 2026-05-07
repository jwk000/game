extends Node
class_name BattleSfxConductor
##
## BattleSfxConductor — subscribes to EventBus battle-event signals
## and pushes routed SFX paths into AudioManager.play_sfx (v0.0.20
## T133).
##
## ─── Architecture ────────────────────────────────────────────────────
## Thin wrapper around BattleSfxRouter (the policy module) +
## AudioManager (the playback module). Owns:
##   - EventBus signal connections (made on _ready, broken on
##     _exit_tree so reloading the BattleScene doesn't double-bind)
##   - Per-path last-play timestamps (Dictionary path -> Time.s)
##   - Decision: route -> throttle check -> play
##
## Lifecycle:
##   - BattleScene._ready instantiates one Conductor as a child node.
##   - Conductor connects to EventBus signals in its own _ready.
##   - Conductor disconnects in _exit_tree (mirrors the v0.0.13 +
##     v0.0.8 patterns for autoload signal subscriptions).
##
## Why a Node, not RefCounted: needs SceneTree to subscribe to
## EventBus autoload + read Time.get_unix_time_from_system() in
## _process-style flows (although we currently use it from signal
## callbacks only). Node parenting also gives us auto-cleanup when
## BattleScene queue_free's.
##
## ─── Headless-Test Safety ────────────────────────────────────────────
## Conductor calls AudioManager.play_sfx directly. AudioManager is an
## autoload — in GUT tests under --headless, autoloads are loaded but
## play_sfx silent-fails on missing audio files. Tests can still
## construct a Conductor under add_child_autofree() and emit synthetic
## EventBus signals to verify the routing/throttle flow without
## producing audio output.

const Router: GDScript = preload("res://scripts/audio/battle_sfx_router.gd")

# ─── State ───────────────────────────────────────────────────────────

## Last-play timestamps per SFX path. Throttling reads + updates this.
var _last_play_times: Dictionary = {}

## Inspector hooks for tests — read-only snapshots.
##
## Tests use these to verify "the conductor saw event X and decided
## to route it to path Y" without instrumenting AudioManager or
## scraping log output.
var _last_routed_path: String = ""
var _last_played_path: String = ""
var _play_count: int = 0


func _ready() -> void:
	# Connect to all relevant battle EventBus signals. The signals are
	# autoload-scoped so they outlive BattleScene; _exit_tree must
	# disconnect cleanly to avoid leaking the connection into the
	# main_menu scene after a Restart.
	var bus := get_node_or_null("/root/EventBus")
	if bus == null:
		# Defensive: tests may run without the autoload registered.
		# Skip cleanly — every test method reads inspector state, not
		# audio output, so a Conductor with no signal sources still
		# works for direct method calls.
		return
	if bus.has_signal("unit_damaged") \
			and not bus.unit_damaged.is_connected(_on_unit_damaged):
		bus.unit_damaged.connect(_on_unit_damaged)
	if bus.has_signal("unit_died") \
			and not bus.unit_died.is_connected(_on_unit_died):
		bus.unit_died.connect(_on_unit_died)
	if bus.has_signal("battle_ended") \
			and not bus.battle_ended.is_connected(_on_battle_ended):
		bus.battle_ended.connect(_on_battle_ended)
	if bus.has_signal("battle_paused") \
			and not bus.battle_paused.is_connected(_on_battle_paused):
		bus.battle_paused.connect(_on_battle_paused)
	if bus.has_signal("battle_resumed") \
			and not bus.battle_resumed.is_connected(_on_battle_resumed):
		bus.battle_resumed.connect(_on_battle_resumed)
	if bus.has_signal("battle_speed_changed") \
			and not bus.battle_speed_changed.is_connected(
				_on_battle_speed_changed):
		bus.battle_speed_changed.connect(_on_battle_speed_changed)


func _exit_tree() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus == null:
		return
	# Disconnect anything we own. Use is_connected guards so a
	# half-bound conductor (test fixture quitting partway) doesn't
	# error out.
	if bus.has_signal("unit_damaged") \
			and bus.unit_damaged.is_connected(_on_unit_damaged):
		bus.unit_damaged.disconnect(_on_unit_damaged)
	if bus.has_signal("unit_died") \
			and bus.unit_died.is_connected(_on_unit_died):
		bus.unit_died.disconnect(_on_unit_died)
	if bus.has_signal("battle_ended") \
			and bus.battle_ended.is_connected(_on_battle_ended):
		bus.battle_ended.disconnect(_on_battle_ended)
	if bus.has_signal("battle_paused") \
			and bus.battle_paused.is_connected(_on_battle_paused):
		bus.battle_paused.disconnect(_on_battle_paused)
	if bus.has_signal("battle_resumed") \
			and bus.battle_resumed.is_connected(_on_battle_resumed):
		bus.battle_resumed.disconnect(_on_battle_resumed)
	if bus.has_signal("battle_speed_changed") \
			and bus.battle_speed_changed.is_connected(
				_on_battle_speed_changed):
		bus.battle_speed_changed.disconnect(_on_battle_speed_changed)


# ─── Signal Callbacks ────────────────────────────────────────────────


func _on_unit_damaged(_unit: Node, amount: int, _source: Node) -> void:
	_route_and_play(Router.route_unit_damaged(amount))


func _on_unit_died(_unit: Node, _killer: Node) -> void:
	_route_and_play(Router.route_unit_died())


func _on_battle_ended(
	_battle_id: String, victor: String, _stats: Dictionary
) -> void:
	_route_and_play(Router.route_battle_ended(victor))


func _on_battle_paused() -> void:
	_route_and_play(Router.route_battle_paused())


func _on_battle_resumed() -> void:
	_route_and_play(Router.route_battle_resumed())


func _on_battle_speed_changed(_multiplier: float) -> void:
	_route_and_play(Router.route_battle_speed_changed())


# ─── Routing + Throttle + Play ───────────────────────────────────────

## Common path for every signal callback. Records the last routed
## path (for tests), checks throttle, and pushes to AudioManager if
## allowed. Empty path is a no-op — avoids polluting last_play_times
## with the "" key.
func _route_and_play(path: String) -> void:
	_last_routed_path = path
	if path == "":
		return
	var now_s: float = _now_seconds()
	if not Router.should_play(path, _last_play_times, now_s):
		return
	_last_play_times[path] = now_s
	_last_played_path = path
	_play_count += 1
	# AudioManager exists as an autoload. play_sfx silent-fails when
	# the file is missing (audio_manager.gd line 120-122) so this is
	# safe to call before the audio sub-team ships SFX assets.
	var am := get_node_or_null("/root/AudioManager")
	if am != null and am.has_method("play_sfx"):
		am.play_sfx(path)


## Wall-clock seconds. Wrapped so tests can override (override path
## is via subclassing in a test fixture, not by patching here — keeps
## this method simple).
func _now_seconds() -> float:
	# Time.get_ticks_msec is monotonic and unaffected by system clock
	# changes; use it instead of Time.get_unix_time_from_system to
	# avoid edge cases on devices with bad RTC sync.
	return Time.get_ticks_msec() / 1000.0


# ─── Test Inspectors ─────────────────────────────────────────────────


## Snapshot of internal state for tests. Returns:
##   {
##     "last_routed_path": String,    # last path Router returned (
##                                    #   may be "" for no-op events)
##     "last_played_path": String,    # last path actually pushed to
##                                    #   AudioManager (post-throttle)
##     "play_count": int,             # how many times play_sfx was
##                                    #   actually called (post-
##                                    #   throttle, post-empty-skip)
##     "last_play_times": Dictionary, # path -> timestamp (defensive
##                                    #   copy)
##   }
func get_inspector() -> Dictionary:
	return {
		"last_routed_path": _last_routed_path,
		"last_played_path": _last_played_path,
		"play_count": _play_count,
		"last_play_times": _last_play_times.duplicate(),
	}


## Test-only entry point. Lets tests directly drive the routing path
## without relying on EventBus emit semantics (which require a
## SceneTree process tick to deliver). Same dispatch as the signal
## callbacks would do — both eventually call _route_and_play.
func test_dispatch_unit_damaged(amount: int) -> void:
	_route_and_play(Router.route_unit_damaged(amount))


func test_dispatch_unit_died() -> void:
	_route_and_play(Router.route_unit_died())


func test_dispatch_battle_ended(victor: String) -> void:
	_route_and_play(Router.route_battle_ended(victor))
