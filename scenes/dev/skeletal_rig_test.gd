extends Node2D
##
## v0.0.6 PoC scene controller — exercises SkeletalUnitRig with placeholder
## ColorRect art so we can validate the runtime BEFORE generating real PNGs.
##
## Provides 4 keyboard shortcuts:
##   1 → idle
##   2 → walk
##   3 → attack
##   4 → death
##   R → restart current animation
## On-screen label shows the active animation + a frame timer.

@onready var _rig: Node2D = $RigHolder/Rig   # SkeletalUnitRig (avoid hard type to skip class_name reload race)
@onready var _label: Label = $UI/StatusLabel
@onready var _hint: Label = $UI/HintLabel

var _anim_name: StringName = &"idle"
var _anim_t: float = 0.0


func _ready() -> void:
	# Make sure debug overlay is on so we can see bone pivots and body frame.
	_rig.debug_draw = true
	_rig.queue_redraw()
	_rig.animation_finished.connect(_on_anim_finished)
	_play(&"idle")
	_hint.text = "[1] idle  [2] walk  [3] attack  [4] death  [R] restart  [ESC] quit"


func _process(delta: float) -> void:
	if _rig.is_playing():
		_anim_t += delta
	_label.text = "anim: %s   t = %.2fs   playing: %s" % [
		_anim_name, _anim_t, "YES" if _rig.is_playing() else "NO",
	]


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k: InputEventKey = event
		match k.keycode:
			KEY_1: _play(&"idle")
			KEY_2: _play(&"walk")
			KEY_3: _play(&"attack")
			KEY_4: _play(&"death")
			KEY_R: _play(_anim_name)
			KEY_ESCAPE: get_tree().quit()


func _play(anim: StringName) -> void:
	_anim_name = anim
	_anim_t = 0.0
	_rig.play(anim)


func _on_anim_finished(anim: StringName) -> void:
	print("[PoC] animation_finished: %s" % anim)
	# After a one-shot, return to idle so the rig stays "alive" on screen.
	if anim == &"attack":
		await get_tree().create_timer(0.2).timeout
		_play(&"idle")
	elif anim == &"death":
		# Stay dead, but flash a hint that 4 was the death animation.
		pass
