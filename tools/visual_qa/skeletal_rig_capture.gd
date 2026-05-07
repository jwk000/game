extends SceneTree
##
## v0.0.6 PoC capture — load SkeletalUnitRig directly (bypass the test scene
## controller so its _on_anim_finished callback can't reset to idle behind
## our back), drive 4 anims, snap PNG mid-animation for each.
##
## Usage:
##   godot --path . --script tools/visual_qa/skeletal_rig_capture.gd

const OUT_DIR := "user://milestone_qa"
## Tag distinguishes the Phase 3 atlas-driven render from earlier outputs:
##   v006_poc — Phase 2 ColorRect placeholders
##   v006_h1  — Phase 2.5 6-bone real PNG parts
##   v006_h1_v2 — Phase 3 12-bone single-atlas render (this milestone)
const VERSION_TAG := "v006_h1_v2"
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
## Capture times chosen to land on the most informative frame:
##   idle    @ 0.5  — mid-bob (head/torso peak displacement)
##   walk    @ 0.0625 — quarter through the 0.5s loop, peak leg swing
##                     (0.125 lands on the cross-over frame which looks
##                      static; 0.0625 is between 0 and 0.25 keyframes)
##   attack  @ 0.30 — between windup peak (0.2) and follow-through (0.35)
##   death   @ 0.95 — near end of 1.0s anim, max body tilt + sword spin
const ANIM_PLAN := [
	["idle",   0.5],
	["walk",   0.0625],
	["attack", 0.30],
	["death",  0.95],
]

## Phase 3 uses human_v2.json (12 bones, no coords — geometry comes from
## art/units_skeletal/{race}/{unit_id}/atlas.json).
const RIG_PATH := "res://data/rigs/human_v2.json"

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
	# Push background WAY behind the rig — atlas.json bone z values can
	# be negative (e.g. weapon z=-2, near-side limbs z=-1) and would
	# disappear behind a z=0 background otherwise.
	bg.z_index = -100
	root.add_child(bg)

	# Ground line for visual reference (where unit's feet should land).
	var line: Line2D = Line2D.new()
	line.points = PackedVector2Array([Vector2(160, 700), Vector2(1760, 700)])
	line.width = 2.0
	line.default_color = Color(0.45, 0.45, 0.5, 1)
	root.add_child(line)

	# Holder positioned at the foot anchor on the ground line.
	# Phase 3: SkeletalUnitRig now applies its own target_size scale (rig
	# is rendered at 128x160 by default), so we scale the holder ~3x to
	# fill the viewport comfortably for QA review (final on-screen ~480px tall).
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
	print("[%s] rig built with %d direct-child bones (race=%s unit_id=%s)" %
		[VERSION_TAG, rig.get_child_count(), RACE, UNIT_ID])
	# Recurse to print every Node2D in the rig + global position so we can
	# spot bones that are off-screen or stacked at the origin.
	_dump_rig_tree(rig, 0)


func _dump_rig_tree(node: Node, depth: int) -> void:
	var indent := "  ".repeat(depth)
	if node is Node2D:
		var n := node as Node2D
		var extra := ""
		if n is Sprite2D:
			var sp := n as Sprite2D
			var tex := sp.texture
			extra = " visible=%s modulate=%s tex=%s" % [
				sp.visible, sp.modulate, tex,
			]
			if tex is AtlasTexture:
				var at := tex as AtlasTexture
				extra += " region=%s" % at.region
		print("%s- %s @local=%s @global=%s scale=%s z=%d%s" %
			[indent, n.name, n.position, n.global_position, n.scale, n.z_index, extra])
	for c in node.get_children():
		_dump_rig_tree(c, depth + 1)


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
