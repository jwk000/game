extends SceneTree
##
## v0.0.7 — capture skeletal rig idle/walk/attack/death frames for every
## human unit that has an atlas.json. Used for visual QA without booting
## the full BattleScene.
##
## Output:
##   user://skeletal_qa/<unit_id>_<anim>_f<frame>.png
##
## Usage:
##   godot --path . --headless --script tools/visual_qa/capture_skeletal_units.gd

const RIG_SCRIPT := preload("res://scripts/units/skeletal_unit_rig.gd")
const OUT_DIR := "user://skeletal_qa"

const UNITS := [
	"h1_squire",
	"h2_longbow",
	"h3_field_priest",
	"h4_sorceress",
	"h5_silver_knight",
	"h8_crusader_captain",
]

const ANIMS := ["idle", "walk", "attack", "death"]
const FRAME_SAMPLES := {
	"idle":   [0.0, 1.0],
	"walk":   [0.0, 0.125, 0.25, 0.375],
	"attack": [0.0, 0.2, 0.35, 0.55],
	"death":  [0.0, 0.5, 1.0],
}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	root.process_mode = Node.PROCESS_MODE_ALWAYS

	# Set up viewport sizing: each capture is one rig frame on a dark bg.
	var window: Window = root
	window.size = Vector2i(640, 800)

	# Build the runner.
	var runner := Node.new()
	root.add_child(runner)
	_run_async(runner)


func _run_async(_runner: Node) -> void:
	for unit_id in UNITS:
		await _capture_unit(unit_id)
	print("[capture_skeletal_units] all done.")
	quit()


func _capture_unit(unit_id: String) -> void:
	print("[capture_skeletal_units] %s" % unit_id)

	# Tear down any old scene tree contents under root (except viewport).
	for c in root.get_children():
		if c.name != "World":
			pass # leave alone
	# Use a stable sub-root we control.
	var world_path := "World"
	var world: Node2D = root.get_node_or_null(world_path) as Node2D
	if world == null:
		world = Node2D.new()
		world.name = "World"
		root.add_child(world)
	# Clear children
	for c in world.get_children():
		c.queue_free()
	await process_frame

	# BG colour rect for contrast.
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.15, 0.18, 1.0)
	bg.size = Vector2(640, 800)
	bg.position = Vector2.ZERO
	world.add_child(bg)

	# Ground line at y=700.
	var ground := Line2D.new()
	ground.points = PackedVector2Array([Vector2(40, 700), Vector2(600, 700)])
	ground.default_color = Color(0.45, 0.45, 0.5)
	ground.width = 2.0
	world.add_child(ground)

	var holder := Node2D.new()
	holder.position = Vector2(320, 700)
	holder.scale = Vector2(3.0, 3.0)
	world.add_child(holder)

	var rig: Node2D = RIG_SCRIPT.new()
	rig.set("rig_path", "res://data/rigs/human_v2.json")
	rig.set("race", "human")
	rig.set("unit_id", unit_id)
	rig.set("auto_play_idle", true)
	rig.set("debug_draw", false)
	holder.add_child(rig)

	# Wait for rig to load + lay out.
	await process_frame
	await process_frame
	await process_frame

	for anim in ANIMS:
		var samples: Array = FRAME_SAMPLES.get(anim, [0.0])
		for t in samples:
			rig.call("stop")
			rig.call("play", StringName(anim))
			# Force-step the rig animation time to the desired sample.
			# rig._anim_time is internal; we drive it by manually
			# calling _process equivalent. Easiest: wait one frame then
			# poke the time directly.
			await process_frame
			# directly seek by setting the internal time variable.
			rig.set("_anim_time", float(t))
			# Manually re-evaluate transforms: rig._physics-style
			# update may live in _process; calling _process won't work
			# directly. Instead, let it process naturally. Wait one
			# more frame so _process runs once.
			await process_frame
			await process_frame
			# capture viewport.
			var img: Image = root.get_viewport().get_texture().get_image()
			var path: String = "%s/%s_%s_t%03d.png" % [
				OUT_DIR, unit_id, anim, int(round(t * 100)),
			]
			img.save_png(ProjectSettings.globalize_path(path))
			print("  saved %s" % path)
