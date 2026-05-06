extends SceneTree
##
## Battle Smoke Test - Spawns BattleScene and watches for victory/defeat.
##
## Run: godot --headless --script res://tests/smoke/battle_smoke.gd
##
## Validates the full combat loop:
##   - UnitData → UnitBase spawn
##   - Auto-targeting
##   - Damage exchange
##   - Death → EventBus.unit_died → BattleScene victory check
##   - battle_ended signal fires

const MAX_FRAMES := 7200  # ~120 seconds at 60 FPS - generous timeout

var battle: Node = null
var battle_ended_emitted: bool = false
var ended_result: String = ""
var ended_stats: Dictionary = {}
var frame_count: int = 0

func _init() -> void:
	print("\n=== BATTLE SMOKE TEST ===\n")
	# Defer setup to next frame so autoloads are initialized.
	process_frame.connect(_on_frame)


func _setup_once() -> void:
	# Listen to EventBus.battle_ended (autoload is at /root/EventBus).
	var event_bus: Node = root.get_node_or_null("EventBus")
	if event_bus == null:
		push_error("FAIL: EventBus autoload not found at /root/EventBus")
		quit(1)
		return
	event_bus.battle_ended.connect(_on_battle_ended)

	# Load and instantiate BattleScene.
	var scene_pack: PackedScene = load("res://scenes/battle/battle_scene.tscn") as PackedScene
	if scene_pack == null:
		push_error("FAIL: Could not load battle_scene.tscn")
		quit(1)
		return

	battle = scene_pack.instantiate()
	root.add_child(battle)
	print("BattleScene instantiated and added to root.")


func _on_frame() -> void:
	frame_count += 1
	if frame_count == 1:
		_setup_once()
		return
	if battle_ended_emitted:
		return
	# Periodic progress dump every 10s.
	if frame_count % 600 == 0:
		print("[t=%.1fs] state:" % (frame_count / 60.0))
		print_battle_state()
	if frame_count >= MAX_FRAMES:
		push_error("FAIL: Battle did not end within %d frames (~%ds)" % [MAX_FRAMES, MAX_FRAMES / 60])
		print_battle_state()
		quit(1)


func _on_battle_ended(battle_id: String, result: String, stats: Dictionary) -> void:
	battle_ended_emitted = true
	ended_result = result
	ended_stats = stats
	print("\n=== BATTLE ENDED ===")
	print("battle_id: %s" % battle_id)
	print("result: %s" % result)
	print("stats: %s" % stats)
	print("frames elapsed: %d (~%.2fs)" % [frame_count, frame_count / 60.0])

	# Wait one more frame to let any teardown run, then quit.
	create_timer(0.5).timeout.connect(func() -> void:
		if result == "victory" or result == "defeat":
			print("\n[SMOKE TEST OK]")
			quit(0)
		else:
			push_error("FAIL: Unexpected result '%s'" % result)
			quit(1)
	)


func print_battle_state() -> void:
	if battle == null:
		print("[battle is null]")
		return
	if battle.has_method("get") and "_friendly_units" in battle:
		var f: Array = battle._friendly_units
		var e: Array = battle._enemy_units
		print("Friendlies (%d):" % f.size())
		for u in f:
			print("  %s" % u)
		print("Enemies (%d):" % e.size())
		for u in e:
			print("  %s" % u)
