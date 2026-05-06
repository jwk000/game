extends Node
##
## Save Manager (Autoload singleton).
##
## v1.0 MVP: single local save slot, JSON-encoded, stored under
## `user://saves/save_slot_0.json`. No cloud, no multi-slot.
##
## Auto-save triggers:
##   - Every 60 seconds during gameplay
##   - On scene transition (battle end, mission complete)
##   - On app quit / pause
##
## Format: pure JSON (human-readable). v1.x may switch to compressed binary
## if size becomes an issue.

const SAVE_DIR: String = "user://saves/"
const SAVE_SLOT_0: String = "user://saves/save_slot_0.json"
const AUTOSAVE_INTERVAL_SEC: float = 60.0
const SAVE_FORMAT_VERSION: String = "0.0.1"

var _autosave_timer: float = 0.0
var _save_in_progress: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_save_dir()
	EventBus.save_requested.connect(_on_save_requested)


func _process(delta: float) -> void:
	_autosave_timer += delta
	if _autosave_timer >= AUTOSAVE_INTERVAL_SEC:
		_autosave_timer = 0.0
		save_game()


func _notification(what: int) -> void:
	# Save on app pause / quit
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()


func _ensure_save_dir() -> void:
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		var err: int = DirAccess.make_dir_recursive_absolute(SAVE_DIR)
		if err != OK:
			push_error("[SaveManager] Failed to create save dir: %d" % err)


func _on_save_requested() -> void:
	save_game()


func save_game(slot_path: String = SAVE_SLOT_0) -> bool:
	if _save_in_progress:
		return false
	_save_in_progress = true

	var data: Dictionary = {
		"version": SAVE_FORMAT_VERSION,
		"timestamp": Time.get_unix_time_from_system(),
		"engine_version": Engine.get_version_info().get("string", ""),
		"game_state": GameState.to_dict(),
	}

	var file: FileAccess = FileAccess.open(slot_path, FileAccess.WRITE)
	if file == null:
		push_error("[SaveManager] Failed to open save file: %s (err %d)" % [slot_path, FileAccess.get_open_error()])
		_save_in_progress = false
		EventBus.save_completed.emit(false)
		return false

	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	_save_in_progress = false
	EventBus.save_completed.emit(true)
	print("[SaveManager] Saved -> %s" % slot_path)
	return true


func load_game(slot_path: String = SAVE_SLOT_0) -> bool:
	if not FileAccess.file_exists(slot_path):
		print("[SaveManager] No save file found at %s" % slot_path)
		EventBus.load_completed.emit(false)
		return false

	var file: FileAccess = FileAccess.open(slot_path, FileAccess.READ)
	if file == null:
		push_error("[SaveManager] Failed to open save file: %s" % slot_path)
		EventBus.load_completed.emit(false)
		return false

	var content: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	var parse_err: int = json.parse(content)
	if parse_err != OK:
		push_error("[SaveManager] JSON parse error at line %d: %s" % [json.get_error_line(), json.get_error_message()])
		EventBus.load_completed.emit(false)
		return false

	var data: Dictionary = json.data
	var saved_version: String = data.get("version", "")
	if saved_version != SAVE_FORMAT_VERSION:
		push_warning("[SaveManager] Save version mismatch: file=%s expected=%s. Migration not yet implemented." % [saved_version, SAVE_FORMAT_VERSION])
		# v1.x: implement migration here
		# For v1.0: just refuse load
		EventBus.load_completed.emit(false)
		return false

	GameState.from_dict(data.get("game_state", {}))
	EventBus.load_completed.emit(true)
	print("[SaveManager] Loaded <- %s" % slot_path)
	return true


func has_save(slot_path: String = SAVE_SLOT_0) -> bool:
	return FileAccess.file_exists(slot_path)


func delete_save(slot_path: String = SAVE_SLOT_0) -> bool:
	if not FileAccess.file_exists(slot_path):
		return false
	var dir: DirAccess = DirAccess.open(SAVE_DIR)
	if dir == null:
		return false
	var filename: String = slot_path.get_file()
	var err: int = dir.remove(filename)
	if err == OK:
		print("[SaveManager] Deleted save: %s" % slot_path)
		return true
	push_error("[SaveManager] Failed to delete save: err %d" % err)
	return false
