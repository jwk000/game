extends SceneTree
##
## v0.0.6 PoC capture — load SkeletalUnitRig directly (bypass the test scene
## controller so its _on_anim_finished callback can't reset to idle behind
## our back), drive 4 anims, snap PNG mid-animation for each.
##
## Usage:
##   godot --path . --script tools/visual_qa/skeletal_rig_capture.gd

const OUT_DIR := "user://milestone_qa"
## When the rig has real PNG parts to load, switch tag so we don't trample
## the ColorRect-placeholder PoC screenshots from the previous milestone.
const VERSION_TAG := "v006_h1"
## Race + unit_id passed to SkeletalUnitRig. Set to "" to fall back to
## ColorRect placeholders (the original PoC behaviour).
const RACE := "human"
const UNIT_ID := "h1_squire"
# Each anim: [name, capture_at_seconds_after_play]
# Pick times where the pose is most informative:
#   idle  @ 0.5  (mid-bob)
#   walk  @ 0.125 (legs at peak swing, in the 0.5s loop)
#   attack @ 0.25 (between windup -100° and recovery +30°)
#   death @ 0.7  (body has fallen ~50°, weapon mid-spin)
const ANIM_PLAN := [
	["idle",   0.5],
	["walk",   0.125],
	["attack", 0.25],
	["death",  0.7],
]

const RIG_PATH := "res://data/rigs/human_basic_v1.json"

var rig: Node2D = null
var captured: int = 0
var step: int = 0
var phase: String = "boot"
var phase_t: float = 0.0
var elapsed: float = 0.0


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	elapsed += root.get_process_delta_time()

	if phase == "boot":
		_build_minimal_scene()
		phase = "settle"
		phase_t = elapsed
		return

	if phase == "settle":
		# Allow viewport to draw a frame before capturing.
		if elapsed - phase_t >= 0.2:
			step = 0
			_start_step()
			phase = "anim"
		return

	if phase == "anim":
		var capture_at: float = float(ANIM_PLAN[step][1])
		if elapsed - phase_t >= capture_at and not rig.has_meta("captured_%d" % step):
			rig.set_meta("captured_%d" % step, true)
			_save("anim_%s" % str(ANIM_PLAN[step][0]))
			step += 1
			if step >= ANIM_PLAN.size():
				_save("final")
				print("[%s] DONE. %d screenshots saved." % [VERSION_TAG, captured])
				print("[%s] user_dir = %s" % [VERSION_TAG,
					ProjectSettings.globalize_path(OUT_DIR)])
				quit()
				return
			_start_step()


## Build a viewport-sized backdrop + a single SkeletalUnitRig at scale 3,
## bypassing the dev scene controller. This guarantees no other code
## resets the animation while we're trying to sample a frame.
func _build_minimal_scene() -> void:
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.13, 0.15, 0.18, 1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.size = Vector2(1920, 1080)
	root.add_child(bg)

	# Ground line for visual reference (where unit's feet should land).
	var line: Line2D = Line2D.new()
	line.points = PackedVector2Array([Vector2(160, 700), Vector2(1760, 700)])
	line.width = 2.0
	line.default_color = Color(0.45, 0.45, 0.5, 1)
	root.add_child(line)

	# Holder positioned at the foot anchor on the ground line, scaled up
	# 3x so the placeholder rectangles read at a comfortable size on a
	# 1080p viewport.
	var holder: Node2D = Node2D.new()
	holder.position = Vector2(960, 700)
	holder.scale = Vector2(3, 3)
	root.add_child(holder)

	var rig_script: GDScript = load("res://scripts/units/skeletal_unit_rig.gd")
	rig = rig_script.new()
	# Set race/unit_id BEFORE rig_path so _ready picks the real PNG path
	# during load_rig() instead of falling back to ColorRect placeholders.
	rig.set("race", RACE)
	rig.set("unit_id", UNIT_ID)
	rig.set("rig_path", RIG_PATH)
	rig.set("auto_play_idle", false)
	rig.set("debug_draw", true)
	holder.add_child(rig)
	rig.queue_redraw()
	print("[%s] rig built with %d bones (race=%s unit_id=%s)" %
		[VERSION_TAG, rig.get_child_count(), RACE, UNIT_ID])


func _start_step() -> void:
	var anim_name: String = str(ANIM_PLAN[step][0])
	rig.call("play", StringName(anim_name))
	phase_t = elapsed
	print("[%s] play: %s" % [VERSION_TAG, anim_name])


func _save(label: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null:
		print("[%s] WARN: viewport image null at label=%s" % [VERSION_TAG, label])
		return
	var out: String = "%s/%s_%s.png" % [OUT_DIR, VERSION_TAG, label]
	img.save_png(ProjectSettings.globalize_path(out))
	captured += 1
	print("[%s %d] %s" % [VERSION_TAG, captured, out])
