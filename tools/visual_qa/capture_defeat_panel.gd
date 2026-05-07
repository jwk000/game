extends SceneTree
##
## Capture defeat-tone BattleResultPanel directly (v0.0.16 T122-F).
##
## Bypasses BattleScene entirely — instantiates a bare BattleResultPanel
## under a synthetic CanvasLayer and feeds it a pre-built defeat stats
## payload via show_result. This avoids the timing fragility of trying
## to force a defeat through the live battle loop (where SQUAD_PRESETS
## naturally end in friendly victory before any cutoff frame can hit).
##
## Captures three frames: pre-pop-in (still inside Stage 0 delay),
## mid-pop-in (Stage 1), and steady (post-animation). Three captures
## are enough to validate the silver tag rest color + no-flash variant.
##
## Usage:
##   godot --path . --script tools/visual_qa/capture_defeat_panel.gd
## Output:
##   user://milestone_qa/v016_defeat_panel_*.png

const PanelScript: GDScript = preload("res://scripts/ui/battle_result_panel.gd")

const OUT_DIR := "user://milestone_qa"
const TAG := "v016_defeat_panel"

# Frame counts measured from when show_result is called.
# Animation timeline (defeat): delay 0-18f, pop-in 18-42f, settle.
const CAPTURE_FRAMES := {
	5: "preanim",   # before pop-in: row alpha=0
	30: "popin",    # mid pop-in: row scaling up
	90: "steady",   # well past 0.70s end: silver rest
}

var _frame_count: int = 0
var _show_at_frame: int = 5  # let one render loop run before show_result
var _show_called: bool = false
var _panel: Node = null
var _layer: CanvasLayer = null


func _build_defeat_stats() -> Dictionary:
	# Plausible mid-fight defeat: friendlies fought hard but couldn't
	# close out — Field Priest carried what they could, score 346.
	# Mirrors a real force_defeat capture I ran earlier this session.
	return {
		"battle_id": "demo_defeat_v016",
		"friendly_alive": 4,
		"enemy_alive": 2,
		"friendly_total": 5,
		"enemy_total": 5,
		"friendly_kills": 3,
		"friendly_deaths": 1,
		"dmg_dealt_to_enemy": 714,
		"dmg_taken_by_friendly": 733,
		"duration_ms": 12_133,
		"mvp": {
			"instance_id": "61740156762",
			"unit_id": "h3_field_priest",
			"display_name": "Field Priest",
			"race": 1,  # GameEnums.Race.HUMAN
			"faction": 1,  # GameEnums.Faction.FRIENDLY
			"kills": 2,
			"dmg_dealt": 146,
			"dmg_taken": 0,
			"alive": true,
			"score": 346.0,
		},
	}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	# Background fill so transparent panel modulate has something to
	# composite against — the captures look sterile without it.
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.08, 0.10, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.offset_right = 0.0
	bg.offset_bottom = 0.0
	root.add_child(bg)
	_layer = CanvasLayer.new()
	_layer.layer = 100
	root.add_child(_layer)
	_panel = PanelScript.new()
	_layer.add_child(_panel)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	_frame_count += 1
	if not _show_called and _frame_count >= _show_at_frame:
		_show_called = true
		var stats: Dictionary = _build_defeat_stats()
		_panel.show_result("defeat", stats)
		print("[CAP] show_result('defeat') called at frame %d" % _frame_count)
	if _show_called:
		var since: int = _frame_count - _show_at_frame
		if CAPTURE_FRAMES.has(since):
			_save("%s_f%03d" % [CAPTURE_FRAMES[since], since])
	if _show_called and _frame_count - _show_at_frame > 100:
		print("[CAP] DONE.")
		quit()


func _save(label: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null:
		print("[CAP] WARN: viewport image null")
		return
	var out: String = "%s/%s_%s.png" % [OUT_DIR, TAG, label]
	img.save_png(ProjectSettings.globalize_path(out))
	print("[CAP] %s @frame=%d" % [out, _frame_count])
