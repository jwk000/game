extends SceneTree
##
## v0.0.7 — non-interactive snapshot driver for the skeletal preview.
##
## Walks every (unit, animation) pair and captures the rig at the
## attack peak (or the midpoint for looping anims) so the validator
## can eyeball-diff motions without driving the GUI tool. The GUI
## tool (scenes/dev/skeletal_preview.tscn) is for live scrubbing.
##
## Output:
##   user://skeletal_qa/<unit>__<anim>__t<peak_ms>.png
##
## Usage:
##   godot --path . --script tools/visual_qa/snapshot_skeletal.gd
## (NOTE: must run WITHOUT --headless because viewport.get_image()
## requires the real renderer.)

const RIG_SCRIPT := preload("res://scripts/units/skeletal_unit_rig.gd")
const ATLAS_ROOT := "res://art/units_skeletal"
const RIG_BY_RACE := {"human": "res://data/rigs/human_v2.json"}


# Same two-tier dispatch as UnitBase: per-unit rig override first, race
# default second. See scripts/units/unit_base.gd._try_setup_skeletal.
func _resolve_rig_path(race: String, unit_id: String) -> String:
	var per_unit := "res://data/rigs/%s.json" % unit_id
	if FileAccess.file_exists(per_unit):
		return per_unit
	return RIG_BY_RACE.get(race, "")
const OUT_DIR := "user://skeletal_qa"

# Per-anim "interesting" sample times (seconds). For attack we
# capture three phases: t≈0.2 (windup peak), t≈0.4 (impact), t≈0.55
# (follow-through) so the validator can see the motion arc. For
# walk we sample at 0.0 (rest), 0.125 (foot lift), 0.25 (mid-stride)
# so leg cycle is obvious. Idle and death just need one frame.
const SAMPLE_TIMES := {
	"idle":   [0.50],
	"walk":   [0.0, 0.125, 0.25],
	"attack": [0.20, 0.40, 0.55],
	"death":  [0.30, 0.50],
}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var window: Window = root
	window.size = Vector2i(720, 900)
	_run_async()


func _run_async() -> void:
	var units := _discover_units()
	if units.is_empty():
		print("[snapshot_skeletal] no atlases found")
		quit()
		return

	for entry in units:
		await _snapshot_unit(entry)
	print("[snapshot_skeletal] done.")
	quit()


func _discover_units() -> Array:
	var found: Array = []
	var root_dir := DirAccess.open(ATLAS_ROOT)
	if root_dir == null:
		return found
	root_dir.list_dir_begin()
	while true:
		var race := root_dir.get_next()
		if race == "":
			break
		if race == "." or race == ".." or not root_dir.current_is_dir():
			continue
		# Don't filter on race here — per-unit rig overrides may
		# exist for non-humanoids on a humanoid race (e.g. h6_catapult
		# under human/). _resolve_rig_path handles the dispatch.
		pass
		var race_dir := DirAccess.open(ATLAS_ROOT + "/" + race)
		if race_dir == null:
			continue
		race_dir.list_dir_begin()
		while true:
			var unit_id := race_dir.get_next()
			if unit_id == "":
				break
			if unit_id == "." or unit_id == ".." or not race_dir.current_is_dir():
				continue
			var atlas_json := "%s/%s/%s/atlas.json" % [ATLAS_ROOT, race, unit_id]
			if FileAccess.file_exists(atlas_json):
				found.append({"race": race, "unit_id": unit_id})
		race_dir.list_dir_end()
	root_dir.list_dir_end()
	found.sort_custom(func(a, b):
		if a.race != b.race: return a.race < b.race
		return a.unit_id < b.unit_id)
	return found


func _snapshot_unit(entry: Dictionary) -> void:
	var world: Node2D = root.get_node_or_null("World") as Node2D
	if world == null:
		world = Node2D.new()
		world.name = "World"
		root.add_child(world)
	for c in world.get_children():
		c.queue_free()
	await process_frame

	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.15, 0.18)
	bg.size = Vector2(720, 900)
	world.add_child(bg)
	var ground := Line2D.new()
	ground.points = PackedVector2Array([Vector2(40, 800), Vector2(680, 800)])
	ground.default_color = Color(0.45, 0.45, 0.5)
	ground.width = 2.0
	world.add_child(ground)

	var holder := Node2D.new()
	holder.position = Vector2(360, 800)
	holder.scale = Vector2(3.5, 3.5)
	world.add_child(holder)

	var rig: Node2D = RIG_SCRIPT.new()
	rig.set("rig_path", _resolve_rig_path(entry.race, entry.unit_id))
	rig.set("race", entry.race)
	rig.set("unit_id", entry.unit_id)
	rig.set("auto_play_idle", false)
	holder.add_child(rig)
	# Three frames: load_rig in _ready (frame 1), ensure children laid
	# out (frame 2), let renderer flush (frame 3).
	await process_frame
	await process_frame
	await process_frame

	var anim_dict: Variant = rig.get("_animations")
	if not (anim_dict is Dictionary):
		print("  [%s] no animations loaded" % entry.unit_id)
		return
	var anims: Array = (anim_dict as Dictionary).keys()
	# Stable: idle / walk / attack / death first.
	var canonical := ["idle", "walk", "attack", "death"]
	anims.sort_custom(func(a, b):
		var ai := canonical.find(String(a))
		var bi := canonical.find(String(b))
		if ai == -1: ai = 999
		if bi == -1: bi = 999
		if ai != bi: return ai < bi
		return String(a) < String(b))

	for an in anims:
		var samples: Variant = SAMPLE_TIMES.get(String(an), [0.3])
		if not (samples is Array):
			samples = [samples]
		for t_var in samples:
			var t: float = float(t_var)
			rig.call("play", StringName(an))
			# Seek directly inside the rig so the sampled frame is
			# deterministic regardless of how the engine schedules
			# _process this tick.
			rig.set("_anim_time", t)
			rig.call("_apply_animation_at_time", t)
			await process_frame
			await process_frame
			var img: Image = root.get_viewport().get_texture().get_image()
			var path: String = "%s/%s__%s__t%03d.png" % [
				OUT_DIR, entry.unit_id, String(an), int(round(t * 100)),
			]
			img.save_png(ProjectSettings.globalize_path(path))
			print("  saved %s" % path)
