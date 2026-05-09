class_name QueueStatusBar extends Control

signal section_clicked(section: StringName)

var _build_btn: Button
var _train_btn: Button
var _research_btn: Button

var _build_name: Label
var _build_progress: ProgressBar
var _build_time: Label
var _build_dot: ColorRect

var _train_name: Label
var _train_progress: ProgressBar
var _train_time: Label
var _train_dot: ColorRect
var _train_queue: Label

var _research_name: Label
var _research_progress: ProgressBar
var _research_time: Label
var _research_dot: ColorRect

var _build_dot_timer: Timer
var _train_dot_timer: Timer
var _research_dot_timer: Timer

func _ready() -> void:
	# Add Theme colors
	
	_build_btn = get_node("HBoxContainer/BuildSection") as Button
	_train_btn = get_node("HBoxContainer/TrainSection") as Button
	_research_btn = get_node("HBoxContainer/ResearchSection") as Button
	
	_build_btn.pressed.connect(func() -> void: section_clicked.emit(&"build"))
	_train_btn.pressed.connect(func() -> void: section_clicked.emit(&"train"))
	_research_btn.pressed.connect(func() -> void: section_clicked.emit(&"research"))

	_build_name = _build_btn.get_node("MarginContainer/VBoxContainer/JobRow/NameLabel") as Label
	_build_progress = _build_btn.get_node("MarginContainer/VBoxContainer/JobRow/ProgressBar") as ProgressBar
	_build_time = _build_btn.get_node("MarginContainer/VBoxContainer/JobRow/TimeLabel") as Label
	_build_dot = _build_btn.get_node("MarginContainer/VBoxContainer/HeaderRow/RedDot") as ColorRect
	
	_train_name = _train_btn.get_node("MarginContainer/VBoxContainer/JobRow/NameLabel") as Label
	_train_progress = _train_btn.get_node("MarginContainer/VBoxContainer/JobRow/ProgressBar") as ProgressBar
	_train_time = _train_btn.get_node("MarginContainer/VBoxContainer/JobRow/TimeLabel") as Label
	_train_dot = _train_btn.get_node("MarginContainer/VBoxContainer/HeaderRow/RedDot") as ColorRect
	_train_queue = _train_btn.get_node("MarginContainer/VBoxContainer/HeaderRow/QueueLabel") as Label

	_research_name = _research_btn.get_node("MarginContainer/VBoxContainer/JobRow/NameLabel") as Label
	_research_progress = _research_btn.get_node("MarginContainer/VBoxContainer/JobRow/ProgressBar") as ProgressBar
	_research_time = _research_btn.get_node("MarginContainer/VBoxContainer/JobRow/TimeLabel") as Label
	_research_dot = _research_btn.get_node("MarginContainer/VBoxContainer/HeaderRow/RedDot") as ColorRect

	_build_dot_timer = Timer.new()
	_build_dot_timer.one_shot = true
	_build_dot_timer.timeout.connect(func() -> void: _build_dot.hide())
	add_child(_build_dot_timer)
	
	_train_dot_timer = Timer.new()
	_train_dot_timer.one_shot = true
	_train_dot_timer.timeout.connect(func() -> void: _train_dot.hide())
	add_child(_train_dot_timer)

	_research_dot_timer = Timer.new()
	_research_dot_timer.one_shot = true
	_research_dot_timer.timeout.connect(func() -> void: _research_dot.hide())
	add_child(_research_dot_timer)
	
	_build_dot.hide()
	_train_dot.hide()
	_research_dot.hide()

	EventBus.construction_completed.connect(_on_construction_completed)
	EventBus.training_completed.connect(_on_training_completed)
	EventBus.tech_researched.connect(_on_tech_researched)
	
	_update_build_idle()
	_update_train_idle()
	_update_research_idle()

func _on_construction_completed(_building_id: String, _queue_slot: int) -> void:
	_build_dot.show()
	_build_dot_timer.start(3.0)

func _on_training_completed(_barracks_id: String, _unit_id: String) -> void:
	_train_dot.show()
	_train_dot_timer.start(3.0)

func _on_tech_researched(_tech_id: String) -> void:
	_research_dot.show()
	_research_dot_timer.start(3.0)

func _process(_delta: float) -> void:
	if TimeManager.is_paused():
		return
		
	_process_build()
	_process_train()
	_process_research()

static func format_duration(remaining_sec: float) -> String:
	if is_nan(remaining_sec) or remaining_sec < 0.0:
		return "--:--"
	
	@warning_ignore("integer_division")
	var r: int = int(remaining_sec)
	if r < 60:
		return "00:%02d" % r
	elif r < 3600:
		@warning_ignore("integer_division")
		var m: int = r / 60
		var s: int = r % 60
		return "%02d:%02d" % [m, s]
	else:
		@warning_ignore("integer_division")
		var h: int = r / 3600
		@warning_ignore("integer_division")
		var m: int = (r % 3600) / 60
		return "%dh %dm" % [h, m]

func _process_build() -> void:
	var jobs: Array = BuildingManager.get_all_jobs()
	if jobs.is_empty():
		_update_build_idle()
		return
		
	@warning_ignore("unsafe_cast")
	var job: ConstructionJob = jobs[0] as ConstructionJob
	var rem: float = maxf(0.0, job.duration_sec - job.elapsed_sec)
	var prog: float = 0.0
	if job.duration_sec > 0.0:
		prog = job.elapsed_sec / job.duration_sec
		
	_build_name.text = _get_building_display_name(job.building_id)
	_build_progress.value = clampf(prog, 0.0, 1.0)
	_build_progress.show()
	_build_time.text = format_duration(rem)
	_build_time.show()

func _update_build_idle() -> void:
	_build_name.text = "idle"
	_build_progress.hide()
	_build_time.hide()

func _process_train() -> void:
	var all_jobs: Array = TrainingManager.get_all_jobs()
	
	var used: int = 0
	var cap: int = 0
	for building_id: StringName in GameState.buildings.keys():
		# check if it's barracks
		var b_data: Dictionary = GameState.buildings[building_id]
		if str(b_data.get("building_id", "")).begins_with("barracks"):
			cap += TrainingManager.get_queue_capacity(building_id)
			used += TrainingManager.get_queue_used(building_id)
			
	if cap == 0 and used == 0:
		_train_queue.text = "0/0"
	else:
		_train_queue.text = "%02d/%02d" % [used, cap]

	if all_jobs.is_empty():
		_update_train_idle()
		return
		
	@warning_ignore("unsafe_cast")
	var job: TrainingJob = all_jobs[0] as TrainingJob
	var rem: float = maxf(0.0, job.duration_sec - job.elapsed_sec)
	var prog: float = 0.0
	if job.duration_sec > 0.0:
		prog = job.elapsed_sec / job.duration_sec
		
	_train_name.text = _get_unit_display_name(job.unit_id)
	_train_progress.value = clampf(prog, 0.0, 1.0)
	_train_progress.show()
	_train_time.text = format_duration(rem)
	_train_time.show()

func _update_train_idle() -> void:
	_train_name.text = "idle"
	_train_progress.hide()
	_train_time.hide()

func _process_research() -> void:
	var active: Dictionary = TechManager.get_active_research()
	if active.is_empty():
		_update_research_idle()
		return
		
	var tech_id: String = active.get("tech_id", "")
	var dur: float = active.get("duration_sec", 0.0)
	var elap: float = active.get("elapsed_sec", 0.0)
	var rem: float = maxf(0.0, dur - elap)
	
	var prog: float = 0.0
	if dur > 0.0:
		prog = elap / dur
		
	_research_name.text = _get_tech_display_name(tech_id)
	_research_progress.value = clampf(prog, 0.0, 1.0)
	_research_progress.show()
	_research_time.text = format_duration(rem)
	_research_time.show()

func _update_research_idle() -> void:
	_research_name.text = "idle"
	_research_progress.hide()
	_research_time.hide()

func _get_building_display_name(id: StringName) -> String:
	var path: String = "res://resources/buildings/human/%s.tres" % id
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res and "display_name" in res:
			return res.get("display_name")
	var s: String = String(id)
	s = s.replace("_human", "").replace("_orc", "").replace("_undead", "")
	return s.capitalize()

func _get_unit_display_name(id: StringName) -> String:
	var path: String = "res://resources/units/human/%s.tres" % id
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res and "display_name" in res:
			return res.get("display_name")
	var s: String = String(id)
	s = s.replace("_human", "").replace("_orc", "").replace("_undead", "")
	return s.capitalize()

func _get_tech_display_name(id: String) -> String:
	var path: String = "res://resources/tech/human/%s.tres" % id
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res and "display_name" in res:
			return res.get("display_name")
	var s: String = id
	s = s.replace("_human", "").replace("_orc", "").replace("_undead", "")
	return s.capitalize()
