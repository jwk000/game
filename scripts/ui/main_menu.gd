extends Control
##
## Main Menu - Bootstrap scene.
##
## v0.0.10 T130: 3 test-battle entry points (Mini / Standard / Hero) +
## Quit. Replaces the single 'Start Game' button that always launched
## the legacy battle_scene.tscn. Each button loads the corresponding
## scenes/test_battles/*.tscn (inherited from BattleScene with
## different preset_id).
##
## Real menu (settings, language, save slots) comes in M2/M3.

const MINI_PATH      := "res://scenes/test_battles/mini_3v3.tscn"
const STANDARD_PATH  := "res://scenes/test_battles/standard_5v5.tscn"
const HERO_PATH      := "res://scenes/test_battles/hero_8v8.tscn"

@onready var version_label: Label = $VBox/VersionLabel
@onready var mini_button: Button = $VBox/MiniButton
@onready var standard_button: Button = $VBox/StandardButton
@onready var hero_button: Button = $VBox/HeroButton
@onready var quit_button: Button = $VBox/QuitButton


func _ready() -> void:
	version_label.text = "v%s  |  Engine %s" % [
		ProjectSettings.get_setting("application/config/version", "0.0.1"),
		Engine.get_version_info().get("string", "unknown"),
	]
	mini_button.pressed.connect(_on_mini_pressed)
	standard_button.pressed.connect(_on_standard_pressed)
	hero_button.pressed.connect(_on_hero_pressed)
	quit_button.pressed.connect(_on_quit_pressed)
	print("[MainMenu] Ready. EventBus alive: %s" % (EventBus != null))


func _on_mini_pressed() -> void:
	_launch_battle(MINI_PATH, "Mini")


func _on_standard_pressed() -> void:
	_launch_battle(STANDARD_PATH, "Standard")


func _on_hero_pressed() -> void:
	_launch_battle(HERO_PATH, "Hero")


func _launch_battle(scene_path: String, label: String) -> void:
	print("[MainMenu] %s pressed - loading %s..." % [label, scene_path])
	GameState.reset_for_new_game()
	get_tree().change_scene_to_file(scene_path)


func _on_quit_pressed() -> void:
	get_tree().quit()
