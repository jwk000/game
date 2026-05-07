extends SceneTree
##
## Verify that BattleSfxConductor receives EventBus signals and
## routes them to the expected SFX paths during a real battle (v0.0.20
## T133).
##
## This is a smoke check — the unit tests already lock the routing
## table and throttle policy. What we want to confirm here is the
## *integration*: does Conductor actually see the signals BattleScene
## fires? Hard to assert from a headless GUT test because EventBus
## subscription depends on autoload + SceneTree lifecycle.
##
## Run:
##   godot --path . --script tools/visual_qa/verify_sfx_routing.gd
##
## Output: prints a per-event tally to stdout showing which SFX paths
## were routed how many times. A successful run looks like:
##   [VERIFY] Conductor saw N events, P plays after throttle:
##     SFX_HIT_LIGHT  -> X plays
##     SFX_HIT_MEDIUM -> Y plays
##     SFX_UNIT_DEATH -> Z plays
##     SFX_BATTLE_VICTORY -> 1 play
##
## A failure looks like all-zeros or a crash.

const RouterScript: GDScript = preload(
	"res://scripts/audio/battle_sfx_router.gd"
)

var battle: Node = null
var frame_count: int = 0
var done: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	frame_count += 1
	if frame_count == 1:
		var pack: PackedScene = load("res://scenes/test_battles/standard_5v5.tscn")
		battle = pack.instantiate()
		root.add_child(battle)
		# Crank speed so the battle resolves quickly — we want a
		# whole victory cycle worth of events without waiting 12s.
		var tm := root.get_node_or_null("/root/TimeManager")
		if tm != null and tm.has_method("set_speed_index"):
			tm.set_speed_index(3)  # 4×
		print("[VERIFY] battle loaded, set 4× speed")
		return
	# Quit when battle ends (we'll see this via the conductor having
	# played the victory or defeat SFX) or after a generous timeout.
	if not done and frame_count > 30:
		var conductor := battle.get_node_or_null("BattleSfxConductor")
		if conductor != null:
			var inspector: Dictionary = conductor.get_inspector()
			var times: Dictionary = inspector["last_play_times"]
			# Battle is finished if we've recorded a victory or defeat sfx.
			var victory_path: String = RouterScript.SFX_BATTLE_VICTORY
			var defeat_path: String = RouterScript.SFX_BATTLE_DEFEAT
			if times.has(victory_path) or times.has(defeat_path):
				done = true
				_dump(inspector)
				quit()
				return
	# Safety cap — give up after 1200 frames (= 20s wallclock or 5s
	# game time at 4×; standard_5v5 typically resolves in 12-13s
	# game time so 1200 frames at 4× is plenty).
	if frame_count > 1200:
		var conductor := battle.get_node_or_null("BattleSfxConductor")
		if conductor != null:
			_dump(conductor.get_inspector())
		print("[VERIFY] TIMEOUT after %d frames" % frame_count)
		quit()


func _dump(inspector: Dictionary) -> void:
	var times: Dictionary = inspector["last_play_times"]
	print("[VERIFY] Conductor saw events, total plays = %d:"
			% int(inspector["play_count"]))
	# Sort by path for stable output across runs.
	var paths: Array = times.keys()
	paths.sort()
	for path in paths:
		print("  %s -> last play at t=%.3f s" % [path, float(times[path])])
	# Annotate which standard paths were exercised, which weren't.
	var standard_paths: Dictionary = {
		"SFX_HIT_LIGHT": RouterScript.SFX_HIT_LIGHT,
		"SFX_HIT_MEDIUM": RouterScript.SFX_HIT_MEDIUM,
		"SFX_HIT_HEAVY": RouterScript.SFX_HIT_HEAVY,
		"SFX_UNIT_DEATH": RouterScript.SFX_UNIT_DEATH,
		"SFX_BATTLE_VICTORY": RouterScript.SFX_BATTLE_VICTORY,
		"SFX_BATTLE_DEFEAT": RouterScript.SFX_BATTLE_DEFEAT,
		"SFX_UI_PAUSE": RouterScript.SFX_UI_PAUSE,
		"SFX_UI_RESUME": RouterScript.SFX_UI_RESUME,
		"SFX_UI_SPEED_CHANGE": RouterScript.SFX_UI_SPEED_CHANGE,
	}
	print("[VERIFY] Coverage:")
	for name in standard_paths:
		var hit: bool = times.has(standard_paths[name])
		print("  %s%s" % ["[X] " if hit else "[ ] ", name])
