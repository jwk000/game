extends Node
##
## Global Event Bus (Autoload singleton).
##
## Usage:
##   EventBus.unit_died.connect(_on_unit_died)
##   EventBus.unit_died.emit(unit_instance)
##
## Design rule: signals defined here are the ONLY cross-module communication
## channel. Modules MUST NOT call each other directly - emit a signal here
## and the listener module connects.
##
## Naming: signals are past-tense lowercase_snake_case verbs (e.g., unit_died).

# ─── Combat Signals ──────────────────────────────────────────────────────────
signal unit_spawned(unit: Node)
signal unit_died(unit: Node, killer: Node)
signal unit_damaged(unit: Node, amount: int, source: Node)
signal unit_healed(unit: Node, amount: int, source: Node)
signal unit_attacked(attacker: Node, target: Node, damage: int)
signal ability_cast(caster: Node, ability_id: String, targets: Array)
signal ability_failed(caster: Node, ability_id: String, reason: String)
signal buff_applied(target: Node, buff_id: String, duration: float)
signal buff_removed(target: Node, buff_id: String)
signal buff_stack_changed(target: Node, buff_id: String, stacks: int)
signal buff_tick(target: Node, buff_id: String, tick_index: int)

# ─── Battle Signals ──────────────────────────────────────────────────────────
signal battle_started(battle_id: String)
signal battle_ended(battle_id: String, victor: String, stats: Dictionary)
signal battle_paused()
signal battle_resumed()
signal battle_speed_changed(multiplier: float)
## v0.0.8 T120 — UI selection events. unit may be null only briefly during
## scene teardown; subscribers should always is_instance_valid-check.
signal unit_selected(unit: Node)
signal unit_deselected()

# ─── Base Camp Signals ───────────────────────────────────────────────────────
signal building_constructed(building_id: String, location: Vector2i)
signal building_upgraded(building_id: String, new_stage: int)
signal building_destroyed(building_id: String)
signal production_started(building_id: String, item_id: String)
signal production_completed(building_id: String, item_id: String)

# ─── M2 Construction Queue Signals ───────────────────────────────────────────
## Emitted when a build/upgrade is enqueued (slot reserved, cost deducted).
signal construction_enqueued(building_id: String, target_level: int, queue_slot: int)
## Emitted on every tick while a job is active. progress in [0.0, 1.0].
signal construction_progress(building_id: String, queue_slot: int, progress: float, remaining_sec: float)
## Emitted when construction finishes (building entered NORMAL stage).
signal construction_completed(building_id: String, queue_slot: int)
## Emitted when player cancels a job (50% refund issued).
signal construction_cancelled(building_id: String, queue_slot: int, refund: Dictionary)

# ─── M2 Training Queue Signals ───────────────────────────────────────────────
## Emitted when a training order joins a barracks queue.
signal training_enqueued(barracks_id: String, unit_id: String, queue_index: int)
## Emitted when a unit finishes training and is added to army roster.
signal training_completed(barracks_id: String, unit_id: String)
## Emitted when training cannot start because population cap blocks it.
## Job is held in queue (not lost); resumes once cap recovers.
signal training_blocked_by_pop(barracks_id: String, unit_id: String)

# ─── M2 Research Queue Signal ────────────────────────────────────────────────
signal research_enqueued(tech_id: String)

# ─── M2 Upkeep / Offline / Queue Slot Signals ────────────────────────────────
## Emitted when food upkeep tier crosses a threshold (50/80 in M2).
## See GameEnums.UpkeepTier.
signal upkeep_tier_changed(new_tier: int, old_tier: int)
## Emitted ONCE on load_game after offline progress is settled.
## summary keys: gold, wood, food, completed_jobs, capped_resources.
signal offline_progress_settled(summary: Dictionary)
## Emitted when a queue slot is unlocked by Hold upgrade.
## queue_type: see GameEnums.QueueType. new_capacity: total slots after unlock.
signal queue_slot_unlocked(queue_type: int, new_capacity: int)

# ─── Economy Signals ─────────────────────────────────────────────────────────
signal resource_changed(resource_type: String, new_amount: int, delta: int)
signal resource_capped(resource_type: String)
signal item_purchased(item_id: String, cost: Dictionary)

# ─── Tech Signals ────────────────────────────────────────────────────────────
signal tech_research_started(tech_id: String)
signal tech_researched(tech_id: String)
## Emitted when player cancels in-progress research (50% refund issued).
## refund keys: gold/wood (Dictionary).
signal tech_research_cancelled(tech_id: String, refund: Dictionary)
signal unit_unlocked(unit_id: String)

# ─── World Map Signals ───────────────────────────────────────────────────────
signal army_dispatched(army_id: String, destination: Vector2i)
signal army_arrived(army_id: String, location: Vector2i)
signal army_returned(army_id: String, spoils: Dictionary)
signal fog_revealed(tile: Vector2i)
signal resource_node_discovered(node_id: String, location: Vector2i)
signal resource_node_depleted(node_id: String)

# ─── Hero / Progression Signals ──────────────────────────────────────────────
signal hero_leveled_up(hero_id: String, new_level: int)
signal hero_skill_learned(hero_id: String, skill_id: String)
signal item_equipped(hero_id: String, item_id: String, slot: String)

# ─── UI / System Signals ─────────────────────────────────────────────────────
signal notification_pushed(notification_data: Dictionary)
signal scene_change_requested(scene_path: String)
signal save_requested()
signal save_completed(success: bool)
signal load_completed(success: bool)
signal language_changed(locale: String)


func _ready() -> void:
	print("[EventBus] Initialized. %d signals registered." % get_signal_list().size())
