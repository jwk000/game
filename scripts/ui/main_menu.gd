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
	# M0: just print, no scene transition yet (T020 will add this)
	print("[MainMenu] Start pressed - battle scene not yet wired (T020).")
	GameState.reset_for_new_game()


func _on_quit_pressed() -> void:
	get_tree().quit()
