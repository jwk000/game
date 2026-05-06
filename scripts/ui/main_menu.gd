extends Control
##
## Main Menu - Bootstrap scene.
##
## M0 minimal version: shows title + "Start Game" / "Quit" buttons.
## Real menu (settings, language, save slots) comes in M2/M3.

@onready var version_label: Label = $VBox/VersionLabel
@onready var start_button: Button = $VBox/StartButton
@onready var quit_button: Button = $VBox/QuitButton


func _ready() -> void:
	version_label.text = "v%s  |  Engine %s" % [
		ProjectSettings.get_setting("application/config/version", "0.0.1"),
		Engine.get_version_info().get("string", "unknown"),
	]
	start_button.pressed.connect(_on_start_pressed)
	quit_button.pressed.connect(_on_quit_pressed)
	print("[MainMenu] Ready. EventBus alive: %s" % (EventBus != null))


func _on_start_pressed() -> void:
	# T020: transition to combat demo.
	print("[MainMenu] Start pressed - loading BattleScene...")
	GameState.reset_for_new_game()
	get_tree().change_scene_to_file("res://scenes/battle/battle_scene.tscn")


func _on_quit_pressed() -> void:
	get_tree().quit()
