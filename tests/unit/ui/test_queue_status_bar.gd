extends GutTest

func test_format_duration_short_seconds() -> void:
	assert_eq(QueueStatusBar.format_duration(42.0), "00:42")

func test_format_duration_minutes() -> void:
	assert_eq(QueueStatusBar.format_duration(134.0), "02:14")

func test_format_duration_hours() -> void:
	assert_eq(QueueStatusBar.format_duration(15780.0), "4h 23m")

func test_format_duration_negative_returns_dashes() -> void:
	assert_eq(QueueStatusBar.format_duration(-5.0), "--:--")

func test_initial_state_all_sections_idle() -> void:
	var bar: QueueStatusBar = preload("res://scenes/ui/queue_status_bar.tscn").instantiate()
	add_child_autofree(bar)
	
	assert_eq(bar._build_name.text, "idle")
	assert_eq(bar._train_name.text, "idle")
	assert_eq(bar._research_name.text, "idle")
	
	assert_false(bar._build_progress.visible)
	assert_false(bar._train_progress.visible)
	assert_false(bar._research_progress.visible)

func test_construction_progress_signal_updates_build_section() -> void:
	TimeManager.set_paused(false)
	# Add dummy job
	var job: ConstructionJob = ConstructionJob.new()
	job.job_id = &"test_job"
	job.building_id = &"farm_human"
	job.duration_sec = 30.0
	job.elapsed_sec = 14.5 # Use .5 so 1 frame of delta won't change the floor value
	BuildingManager._jobs[job.job_id] = job
	BuildingManager._slot_to_job[0] = String(job.job_id)
	
	var bar: QueueStatusBar = preload("res://scenes/ui/queue_status_bar.tscn").instantiate()
	add_child_autofree(bar)
	
	bar._process(0.016)
	
	assert_eq(bar._build_name.text, "Farm")
	assert_eq(bar._build_time.text, "00:15")
	assert_true(bar._build_progress.visible)
	assert_almost_eq(bar._build_progress.value, 0.5, 0.05)
	
	BuildingManager._jobs.clear()
	BuildingManager._slot_to_job[0] = ""

func test_paused_time_does_not_advance_countdown() -> void:
	TimeManager.set_paused(false)
	var job: ConstructionJob = ConstructionJob.new()
	job.job_id = &"test_job"
	job.building_id = &"farm_human"
	job.duration_sec = 30.0
	job.elapsed_sec = 15.0
	BuildingManager._jobs[job.job_id] = job
	BuildingManager._slot_to_job[0] = String(job.job_id)
	
	var bar: QueueStatusBar = preload("res://scenes/ui/queue_status_bar.tscn").instantiate()
	add_child_autofree(bar)
	
	bar._process(0.016)
	assert_eq(bar._build_time.text, "00:15")
	
	TimeManager.set_paused(true)
	
	job.elapsed_sec = 20.0 # Time passed but paused
	bar._process(0.016)
	
	assert_eq(bar._build_time.text, "00:15")
	
	TimeManager.set_paused(false)
	bar._process(0.016)
	
	assert_eq(bar._build_time.text, "00:10") # Updated now
	
	BuildingManager._jobs.clear()
	BuildingManager._slot_to_job[0] = ""

func test_training_queue_aggregates_across_barracks() -> void:
	TimeManager.set_paused(false)
	GameState.buildings = {
		"barracks_human_r1_c1": {"building_id": "barracks_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL},
		"barracks_human_r1_c2": {"building_id": "barracks_human", "level": 1, "stage": GameEnums.BuildingStage.NORMAL}
	}
	
	TrainingManager._jobs.clear()
	var job1: TrainingJob = TrainingJob.new()
	job1.job_id = &"test_train_1"
	job1.unit_id = &"squire_human"
	job1.building_slot_id = &"barracks_human_r1_c1"
	job1.duration_sec = 10.0
	job1.elapsed_sec = 2.0
	TrainingManager._jobs[job1.job_id] = job1
	TrainingManager._queues[String(job1.building_slot_id)] = [job1]
	
	var job2: TrainingJob = TrainingJob.new()
	job2.job_id = &"test_train_2"
	job2.unit_id = &"squire_human"
	job2.building_slot_id = &"barracks_human_r1_c2"
	job2.duration_sec = 10.0
	job2.elapsed_sec = 0.0
	TrainingManager._jobs[job2.job_id] = job2
	TrainingManager._queues[String(job2.building_slot_id)] = [job2]
	
	var bar: QueueStatusBar = preload("res://scenes/ui/queue_status_bar.tscn").instantiate()
	add_child_autofree(bar)
	
	bar._process(0.016)
	
	assert_eq(bar._train_queue.text, "02/04") # Cap is level*2 = 2 per barracks
	assert_eq(bar._train_name.text, "Squire")
	
	GameState.buildings.clear()
	TrainingManager._jobs.clear()
	TrainingManager._queues.clear()

func test_research_active_shown_after_enqueue() -> void:
	TimeManager.set_paused(false)
	TechManager._active_research = {
		"tech_id": "t1_iron_weapons",
		"duration_sec": 120.0,
		"elapsed_sec": 30.0
	}
	
	var bar: QueueStatusBar = preload("res://scenes/ui/queue_status_bar.tscn").instantiate()
	add_child_autofree(bar)
	
	bar._process(0.016)
	
	assert_eq(bar._research_name.text, "Iron Weapons")
	assert_eq(bar._research_time.text, "01:30")
	assert_true(bar._research_progress.visible)
	assert_almost_eq(bar._research_progress.value, 0.25, 0.05)
	
	TechManager._active_research.clear()

func test_completion_signal_shows_red_dot() -> void:
	var bar: QueueStatusBar = preload("res://scenes/ui/queue_status_bar.tscn").instantiate()
	add_child_autofree(bar)
	
	assert_false(bar._build_dot.visible)
	
	EventBus.construction_completed.emit("farm_human", 0)
	
	assert_true(bar._build_dot.visible)

func test_red_dot_hides_after_timeout() -> void:
	var bar: QueueStatusBar = preload("res://scenes/ui/queue_status_bar.tscn").instantiate()
	add_child_autofree(bar)
	
	EventBus.construction_completed.emit("farm_human", 0)
	assert_true(bar._build_dot.visible)
	
	await get_tree().create_timer(3.5).timeout
	
	assert_false(bar._build_dot.visible)

func test_section_click_emits_signal() -> void:
	var bar: QueueStatusBar = preload("res://scenes/ui/queue_status_bar.tscn").instantiate()
	add_child_autofree(bar)
	
	watch_signals(bar)
	
	bar._build_btn.pressed.emit()
	assert_signal_emitted_with_parameters(bar, "section_clicked", [&"build"])

	BuildingManager._jobs.clear()
	BuildingManager._slot_to_job[0] = ""
