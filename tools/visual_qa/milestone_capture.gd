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
## CLI overrides (set via `--` after the script path; everything after
## `--` is forwarded to OS.get_cmdline_user_args()):
##   --tag=v010_mini      Tag prefix for filenames (default: v010)
##   --scene=res://...    Scene to load (default: res://scenes/battle/battle_scene.tscn)
##   --force-defeat       v0.0.16 T122-F: at frame 60 the script calls
##                        BattleScene._finish_battle("defeat") directly
##                        so the result panel renders the defeat-tone
##                        MVP variant. Without this flag, all bundled
##                        test battles end in friendly victory because
##                        SQUAD_PRESETS were tuned that way.
##
## Example for v0.0.10 T130 cross-preset capture run:
##   godot --path . --script tools/visual_qa/milestone_capture.gd -- \
##       --tag=v010_mini --scene=res://scenes/test_battles/mini_3v3.tscn

var battle: Node = null
var frame_count: int = 0
var captured: int = 0
var first_ranged_captured := false
var first_splash_captured := false
var victory_captured := false
var battle_finished := false

# Timeline samples @ 60fps: t=0.5s, 3s, 6s, 12s, 20s, 30s, 40s.
# v0.0.17 T120-F adds 410 / 430 / 450 — a tight burst right after the
# 4× UI demo at frame 394. By that frame multiple units are typically
# trading hits per tick (4× pace + closed range), so we get high
# odds of catching a floating damage label mid-flight in at least
# one frame.
const TIMELINE_FRAMES := [30, 180, 360, 410, 430, 450, 720, 1200, 1800, 2400]

# v0.0.8 T120 — orchestrate UI demos at chosen frames so screenshots
# show the SpeedPanel + UnitInfoPanel in their various states.
# Format: { frame: action_name }
const V008_UI_TIMELINE := {
	# Stay at 1× for early frames so we get a normal-pace overview shot.
	30: "demo_select_unit",   # select knight at frame 30 → panel visible by 60
	90: "demo_speed_slow",    # 0.5× pace; capture lingering combat at slow-mo
	180: "demo_speed_normal", # back to 1×
	240: "demo_speed_2x",     # 2× to push the battle along
	300: "demo_pause",        # pause UI demo (speed buttons all dim)
	330: "demo_resume",       # resume — pause highlight clears, 1× active
	390: "demo_speed_4x",     # final 4× to actually finish the battle
}
const OUT_DIR := "user://milestone_qa"
const MAX_FRAMES := 3600  # 60s safety cap
const DEFAULT_SCENE_PATH := "res://scenes/battle/battle_scene.tscn"
const DEFAULT_TAG := "v010"
# v0.0.10 T130 — VERSION_TAG / scene_path are now CLI-parametrized so
# the same script can drive 3 separate runs (mini / standard / hero)
# without code edits.
var VERSION_TAG: String = DEFAULT_TAG
var scene_path: String = DEFAULT_SCENE_PATH
# v0.0.16 T122-F — when true, force a defeat outcome part-way through
# the battle. Used to capture defeat-tone MVP entrance variant for
# Vision QA. We pick frame 600 (≈10 seconds in) so per-unit stats
# already have meaningful damage/kill counts — STANDARD preset's
# anchors are ±950px, so units take ~5-7 seconds to close to attack
# range. Calling defeat earlier leaves the MVP row empty (no friendly
# contribution to score), which would hide the row entirely and
# defeat the purpose of the capture. The 4× speed demo at frame 394
# helps push the battle along before the cutoff.
var force_defeat: bool = false
const FORCE_DEFEAT_AT_FRAME: int = 600

var _pending: Array = []   # [[label, fire_at_frame], ...]
var _finish_at_frame: int = -1

func _init() -> void:
	# v0.0.10 T130 — parse CLI flags forwarded after `--`. We accept
	# both `--tag=foo` and `--tag foo` styles for friendliness; the
	# helper below normalizes both.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tag="):
			VERSION_TAG = arg.substr("--tag=".length())
		elif arg.begins_with("--scene="):
			scene_path = arg.substr("--scene=".length())
		elif arg == "--force-defeat":
			force_defeat = true
	print("[MQA] VERSION_TAG=%s scene_path=%s force_defeat=%s"
			% [VERSION_TAG, scene_path, str(force_defeat)])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	process_frame.connect(_on_frame)

func _on_frame() -> void:
	frame_count += 1
	_process_pending()

	if frame_count == 1:
		var pack: PackedScene = load(scene_path)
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

	# v0.0.16 T122-F — trigger defeat outcome at the configured
	# frame so we can capture the defeat-tone MVP variant.
	# The battle has been running for 1.0s at this point so units
	# have likely traded a few hits and per-unit stats are
	# meaningful (an enemy unit will be the MVP since they actually
	# scored kills... wait, _finish_battle picks friendly MVP only).
	# That's still informative — even a losing friendly side has a
	# best-performer; if nobody on friendly side did anything the
	# panel hides the row gracefully (v0.0.14 contract).
	if force_defeat and frame_count == FORCE_DEFEAT_AT_FRAME \
			and battle != null and battle.has_method("_finish_battle"):
		print("[MQA] force_defeat: calling battle._finish_battle('defeat')")
		battle._finish_battle("defeat")

	# v0.0.8 T120 UI demo orchestration. Each entry triggers the action
	# (press a button / select a unit / pause), then schedules a capture
	# 4 frames later so the highlight tween has time to settle.
	if V008_UI_TIMELINE.has(frame_count):
		_run_v008_ui_action(V008_UI_TIMELINE[frame_count])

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
# v0.0.9 T122: with the new BattleResultPanel we want a clean snapshot
# of the stats grid AFTER the 0.20s fade-in tween settles. Capturing
# at +4f shows the title mid-fade (good for UX validation) and at +30f
# / +60f the panel is fully opaque with all 6 stat rows readable.
func _on_battle_ended(battle_id, victor, stats) -> void:
	if victory_captured:
		return
	victory_captured = true
	var safe_victor := str(victor).replace(" ", "_")
	_schedule_capture("battle_end_%s_fade" % safe_victor, 4)
	_schedule_capture("battle_end_%s_panel" % safe_victor, 30)
	_schedule_capture("battle_end_%s_steady" % safe_victor, 60)
	# Allow 90 frames (1.5s) post-victory for tween + capture pipeline.
	_finish_at_frame = frame_count + 90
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

## v0.0.8 T120 — drive the new HUD widgets so capture screenshots
## demonstrate them in their various states.
func _run_v008_ui_action(action: String) -> void:
	var tm := root.get_node_or_null("/root/TimeManager")
	match action:
		"demo_speed_slow":
			if tm != null: tm.set_speed_index(0)
		"demo_speed_normal":
			if tm != null: tm.set_speed_index(1)
		"demo_speed_2x":
			if tm != null: tm.set_speed_index(2)
		"demo_speed_4x":
			if tm != null: tm.set_speed_index(3)
		"demo_pause":
			if tm != null: tm.pause()
		"demo_resume":
			if tm != null:
				tm.resume()
				tm.set_speed_index(1)
		"demo_select_unit":
			# Programmatic selection so the panel is visible in capture.
			var bus := root.get_node_or_null("/root/EventBus")
			var live: Array = []
			if battle != null and battle.has_method("get_all_live_units"):
				live = battle.get_all_live_units()
			if bus != null and live.size() > 0:
				bus.unit_selected.emit(live[0])
	# Capture 4 frames later — gives Tween + UI overrides time to settle.
	_schedule_capture("ui_%s" % action, 4)


func _save(label: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null:
		print("[MQA] WARN: viewport image null at frame %d (label=%s)" % [frame_count, label])
		return
	var out: String = "%s/%s_%s.png" % [OUT_DIR, VERSION_TAG, label]
	img.save_png(ProjectSettings.globalize_path(out))
	captured += 1
	print("[MQA %d] %s @frame=%d" % [captured, out, frame_count])
