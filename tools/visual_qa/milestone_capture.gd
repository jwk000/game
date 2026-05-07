extends SceneTree
##
## Milestone Acceptance Capture (Simulator/Editor renderer).
##
## Runs BattleScene to completion (max 60s wall, ~3600 frames @60fps),
## captures viewport to PNG at fixed timeline points + on first ranged hit
## (with shorter delay so projectile is mid-flight, not post-impact)
## + on first splash hit + on victory.
##
## Usage:
##   godot --path . --script tools/visual_qa/milestone_capture.gd
## Output:
##   user://milestone_qa/<version>_*.png
##   (default user-dir on macOS: ~/Library/Application Support/Godot/app_userdata/<project>/)
##
## CLI overrides (set via -- before script if needed):
##   --version=v002    Tag prefix for filenames (default: v002)

var battle: Node = null
var frame_count: int = 0
var captured: int = 0
var first_ranged_captured := false
var first_splash_captured := false
var victory_captured := false
var battle_finished := false

# Timeline samples @ 60fps: t=0.5s, 3s, 6s, 12s, 20s, 30s, 40s
const TIMELINE_FRAMES := [30, 180, 360, 720, 1200, 1800, 2400]
const OUT_DIR := "user://milestone_qa"
const MAX_FRAMES := 3600  # 60s safety cap
const VERSION_TAG := "v007"

var _pending: Array = []   # [[label, fire_at_frame], ...]
var _finish_at_frame: int = -1

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	process_frame.connect(_on_frame)

func _on_frame() -> void:
	frame_count += 1
	_process_pending()

	if frame_count == 1:
		var pack: PackedScene = load("res://scenes/battle/battle_scene.tscn")
		battle = pack.instantiate()
		root.add_child(battle)
		# Late-bind autoload signals after scene tree is ready.
		var bus := root.get_node_or_null("/root/EventBus")
		if bus != null:
			if bus.has_signal("unit_attacked") and not bus.unit_attacked.is_connected(_on_unit_attacked):
				bus.unit_attacked.connect(_on_unit_attacked)
			if bus.has_signal("battle_ended") and not bus.battle_ended.is_connected(_on_battle_ended):
				bus.battle_ended.connect(_on_battle_ended)
		print("[MQA] battle loaded, viewport=%s" % str(root.size))
		return

	if frame_count in TIMELINE_FRAMES:
		_save("timeline_f%04d" % frame_count)

	if _finish_at_frame > 0 and frame_count >= _finish_at_frame:
		battle_finished = true

	if frame_count >= MAX_FRAMES or battle_finished:
		_save("final_f%04d" % frame_count)
		print("[MQA] DONE. %d screenshots saved." % captured)
		print("[MQA] user_dir = %s" % ProjectSettings.globalize_path(OUT_DIR))
		quit()

func _on_unit_attacked(attacker, target, damage) -> void:
	if attacker == null or not is_instance_valid(attacker):
		return
	var data = attacker.get("data") if attacker.has_method("get") else null
	if data == null:
		return
	var attack_range: int = data.attack_range if "attack_range" in data else 1
	var splash: float = data.splash_radius if "splash_radius" in data else 0.0
	# Capture EARLIER (frame+2) so projectile is still in mid-flight visible.
	# 8-frame delay was post-impact (queue_free already fired).
	if splash > 0.0 and not first_splash_captured:
		first_splash_captured = true
		_schedule_capture("splash_first_dmg%d" % int(damage), 2)
		# Also capture impact resolution at +6 frames (catch splash radius if VFX added later).
		_schedule_capture("splash_impact_dmg%d" % int(damage), 6)
	elif attack_range > 1 and splash <= 0.0 and not first_ranged_captured:
		first_ranged_captured = true
		_schedule_capture("ranged_first_dmg%d" % int(damage), 2)

# battle_ended(battle_id: String, victor: String, stats: Dictionary)
func _on_battle_ended(battle_id, victor, stats) -> void:
	if victory_captured:
		return
	victory_captured = true
	var safe_victor := str(victor).replace(" ", "_")
	_schedule_capture("battle_end_%s" % safe_victor, 4)
	_schedule_capture("battle_end_%s_post" % safe_victor, 30)
	# Allow 60 frames (1s) post-victory for banner to render.
	_finish_at_frame = frame_count + 60
	print("[MQA] battle_ended: id=%s victor=%s stats=%s" % [str(battle_id), str(victor), str(stats)])

func _schedule_capture(label: String, delay_frames: int) -> void:
	_pending.append([label, frame_count + delay_frames])

func _process_pending() -> void:
	var still: Array = []
	for entry in _pending:
		if frame_count >= entry[1]:
			_save(entry[0])
		else:
			still.append(entry)
	_pending = still

func _save(label: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null:
		print("[MQA] WARN: viewport image null at frame %d (label=%s)" % [frame_count, label])
		return
	var out: String = "%s/%s_%s.png" % [OUT_DIR, VERSION_TAG, label]
	img.save_png(ProjectSettings.globalize_path(out))
	captured += 1
	print("[MQA %d] %s @frame=%d" % [captured, out, frame_count])
