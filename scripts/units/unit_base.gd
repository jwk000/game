extends CharacterBody2D
class_name UnitBase

# preload (instead of relying on class_name registration via global_script_class_cache)
# so a fresh checkout / headless test run resolves the loader without
# needing an editor pass first.
const _SpriteLoader := preload("res://scripts/units/unit_sprite_loader.gd")
##
## UnitBase - Runtime instance of a unit on the battlefield.
##
## Combines:
##   - UnitData (immutable template, the "type")
##   - Runtime state: current_hp, current_mp, faction, target, alive flag
##   - Movement (CharacterBody2D + simple seek)
##   - Combat tick (auto-attack nearest enemy in range)
##   - Placeholder visuals (ColorRect tinted by faction)
##
## M0 scope: minimum viable to get 2 units fighting in T014.
## M1 scope: real pathfinding (T100), proper attack types (T101), abilities, buffs.
##
## Usage:
##   var unit := UnitBase.spawn(unit_data, faction, world_pos, parent)
##   unit.set_target(other_unit)
##
## Reference: docs/06-combat-skills/README.md §6.2 unit AI behavior

# ─── Configuration (set on spawn) ────────────────────────────────────────────

## The static template. Read-only at runtime.
@export var data: UnitData = null

## Which side is this unit on. Determines who it'll auto-target.
@export var faction: GameEnums.Faction = GameEnums.Faction.NEUTRAL

# ─── Runtime State ───────────────────────────────────────────────────────────

var current_hp: int = 0
var current_mp: int = 0
var is_alive_flag: bool = true

## Current attack target (another UnitBase). Null = no target.
var current_target: UnitBase = null

## Time accumulator for next attack swing (in seconds).
## When >= attack_interval, can fire an attack and reset.
var _attack_cooldown: float = 0.0

## Per-unit buff manager (T111). Holds active BuffInstance grouped by buff_id
## and enforces stacking rules. Created in _ready().
var buffs: BuffManager = null

## Per-unit ability registry (T110). Holds AbilityInstance for each ability_id
## defined in data.abilities[]. Populated in _ready() if data has abilities.
var abilities: AbilityRegistry = null

## Per-unit movement state (path + cursor + repath timer).
## Lazily initialized on first physics tick to avoid Resource-load order issues.
## M1 (T100.6): real path-following + boids steering when BattleScene context exists.
var _movement_ctrl: MovementController = null

## Cached refs to BattleScene context (terrain_map, pathfinder, boids).
## Resolved on first use by querying group "battle_scene".
## All optional — if any are null, falls back to straight-line seek.
var _battle_scene: Node = null
var _ctx_resolved: bool = false

## v0.0.7 T113-A — currently-running hit-flash tween, kept so that a
## new hit can pre-empt a still-running flash without leaving the body
## stuck on the flash color.
var _hit_flash_tween: Tween = null

# ─── Local Signals (in addition to EventBus) ─────────────────────────────────

signal hp_changed(current: int, maximum: int)
signal died(killer: UnitBase)
signal target_changed(new_target: UnitBase)

# ─── Visual Children (created on spawn) ──────────────────────────────────────

## Real animated sprite when art is available (T113). Null on units without
## sprites (e.g. orc / undead races until art ships) — falls back to _visual.
## v0.0.6 Phase 3: when atlas-driven skeletal art is present this is replaced
## by `_skeletal` (a SkeletalUnitRig). Both expose the same play()/stop() API
## so the rest of UnitBase doesn't care which renderer is active. We dispatch
## via `_set_anim_state`, `_update_facing`, etc. checking which is non-null.
var _sprite: AnimatedSprite2D = null

## v0.0.6 Phase 3 — JSON-driven skeletal rig built from
##   art/units_skeletal/{race}/{unit_id}/atlas.json + atlas_rgba.png
##   data/rigs/{rig_id}.json (e.g. human_v2.json)
## v0.0.8: deprecated as primary; kept as **fallback** below SeqAtlasUnitRig
## because skeletal stitching from AI-generated atlases never reliably
## converged. Skeletal code/assets stay shipped so we can A/B compare and
## so units that haven't yet been re-baked as sequence atlases still render.
var _skeletal: Node2D = null   # actually SkeletalUnitRig but kept Node2D-typed
							   # to avoid forcing a class import in headless tests

## v0.0.8 — Sequence-frame atlas rig. Highest priority renderer when an
##   art/units_seq/{race}/{unit_id}/atlas.json is present. See
##   docs/03-units-races/units-sequence-atlas-spec.md for the file format.
## Stored as Node2D for the same headless-test reason as `_skeletal`.
var _seq_rig: Node2D = null

## ColorRect placeholder. Used as fallback when no sprite_frames load, AND
## also kept around for headless smoke tests that don't load actual PNGs.
var _visual: ColorRect = null

var _hp_bar: ColorRect = null
var _hp_bar_bg: ColorRect = null
var _label: Label = null

## Current animation state. One of: &"idle" / &"walk" / &"attack" / &"hit" / &"death".
## Drives _sprite.play(...) transitions via _set_anim_state(); the death state
## is sticky (once entered, no further transitions occur).
##
## v0.0.8.1 — &"hit" was added. The state name "death" is kept here for
## historical reasons (and to avoid touching the AnimatedSprite2D /
## SkeletalUnitRig fallback paths that already use it); SeqAtlasUnitRig
## maps "death" → "die" in _set_anim_state below to satisfy the new spec.
var _anim_state: StringName = &"idle"

## Last horizontal facing direction (-1 = left, +1 = right). Updated whenever
## velocity has meaningful x or we're attacking a target — used to flip the
## sprite. Default +1 so right-facing source art (most M1 units) reads
## naturally on first spawn.
##
## v0.0.5: smoothed via `_facing_visual` to avoid the "instantaneous turn"
## complaint when units swap targets / boids briefly nudges them backwards.
## We still snap _facing_x to discrete sign immediately (logic), but the
## sprite's flip_h reads from _facing_visual which eases toward _facing_x.
var _facing_x: float = 1.0

## Smoothly-eased visual facing in the range [-1, +1]. Crosses 0 only when
## the unit has actually committed to turning, which prevents flicker when
## velocity hovers near 0 horizontal.
var _facing_visual: float = 1.0

## Hysteresis band on horizontal velocity for facing flips. Below this we
## DO NOT update the target facing — kills the "flickers between L and R
## while charging straight up" problem.
const FACING_VELOCITY_DEADZONE: float = 12.0


# ─── Lifecycle ───────────────────────────────────────────────────────────────

func _ready() -> void:
	if data == null:
		push_error("[UnitBase] No UnitData assigned. Cannot initialize.")
		queue_free()
		return

	# Hydrate runtime state from template.
	current_hp = data.max_hp
	current_mp = data.max_mp
	is_alive_flag = true

	# T111: Per-unit buff manager (replaces M0 placeholder _active_buffs Array).
	buffs = BuffManager.new(self)

	# T110: Build per-unit ability registry from data.abilities[].
	# Empty for units without abilities (e.g. squire, longbow).
	abilities = AbilityRegistry.new(self)
	abilities.load_from_unit_data(data)

	# Configure CharacterBody2D collision shape.
	_ensure_collision_shape()

	# Build placeholder visuals (24x24 colored rect + HP bar above).
	_ensure_visuals()

	# Set physics layer based on faction (per project.godot layer_names).
	_apply_collision_layer()

	# Notify EventBus.
	EventBus.unit_spawned.emit(self)


func _physics_process(delta: float) -> void:
	if not is_alive_flag:
		return
	if TimeManager != null and TimeManager.is_paused():
		return

	# Apply time-scale multiplier (1x/2x/4x speed via TimeManager).
	var scale: float = 1.0
	if TimeManager != null and TimeManager.has_method("get_speed"):
		scale = TimeManager.get_speed()
	var scaled_delta: float = delta * scale

	_tick_combat(scaled_delta)
	_tick_movement(scaled_delta)
	_tick_regen(scaled_delta)
	_tick_abilities(scaled_delta)
	_tick_buffs(scaled_delta)


# ─── Public API ──────────────────────────────────────────────────────────────

## Static factory: spawn a unit with given data, faction, position, and parent node.
## Returns the spawned UnitBase or null on error.
static func spawn(
	unit_data: UnitData,
	unit_faction: GameEnums.Faction,
	world_pos: Vector2,
	parent: Node,
) -> UnitBase:
	if unit_data == null:
		push_error("[UnitBase.spawn] unit_data is null")
		return null
	if parent == null:
		push_error("[UnitBase.spawn] parent is null")
		return null

	var unit: UnitBase = UnitBase.new()
	unit.data = unit_data
	unit.faction = unit_faction
	unit.global_position = world_pos
	parent.add_child(unit)
	return unit


## Apply damage to this unit. Caller is responsible for damage-type math
## (use UnitData.compute_damage_to() for the typed/armored amount).
func take_damage(amount: int, source: UnitBase = null) -> void:
	if not is_alive_flag:
		return
	if amount <= 0:
		return

	current_hp = maxi(0, current_hp - amount)
	hp_changed.emit(current_hp, data.max_hp)
	EventBus.unit_damaged.emit(self, amount, source)
	_update_hp_bar()

	# v0.0.7 T113-A — hit-flash: brief white-ish punch on the body so the
	# player feels the impact even when the damage number itself is small.
	# Skipped on the lethal hit because _play_death_visual will take over
	# the body's modulate channel one frame later.
	if current_hp > 0:
		_play_hit_flash()
		# v0.0.8.1 — drive the sequence-frame state machine into HIT state
		# (synthetic action: posture is held at idle frame 0, hit_flash
		# above does the visual punch, the rig auto-bounces back to
		# walk/idle when hit duration elapses). Skipped on lethal hit
		# because _die → death state preempts everything.
		# We use _set_anim_state so the call routes through whichever
		# renderer is active; SkeletalUnitRig / AnimatedSprite2D paths
		# don't have a hit animation and silently no-op (see
		# _set_anim_state's renderer switch).
		_set_anim_state(&"hit")

	if current_hp == 0:
		_die(source)


## Heal this unit (capped at max_hp).
func heal(amount: int, source: UnitBase = null) -> void:
	if not is_alive_flag:
		return
	if amount <= 0:
		return

	var actual: int = mini(amount, data.max_hp - current_hp)
	if actual == 0:
		return

	current_hp += actual
	hp_changed.emit(current_hp, data.max_hp)
	EventBus.unit_healed.emit(self, actual, source)
	_update_hp_bar()


## Set the target for auto-attack. Pass null to clear.
func set_target(target: UnitBase) -> void:
	if current_target == target:
		return
	current_target = target
	target_changed.emit(target)


func is_alive() -> bool:
	return is_alive_flag


func is_enemy_of(other: UnitBase) -> bool:
	if other == null or not other.is_alive():
		return false
	if faction == GameEnums.Faction.NEUTRAL or other.faction == GameEnums.Faction.NEUTRAL:
		return false
	return faction != other.faction


## Distance to another unit in pixels.
func distance_to_unit(other: UnitBase) -> float:
	if other == null:
		return INF
	return global_position.distance_to(other.global_position)


# ─── Combat Tick ─────────────────────────────────────────────────────────────

func _tick_combat(delta: float) -> void:
	if data == null:
		return

	# Drop dead targets immediately.
	if current_target != null and not current_target.is_alive():
		set_target(null)

	# Tick attack cooldown.
	if _attack_cooldown > 0.0:
		_attack_cooldown = maxf(0.0, _attack_cooldown - delta)

	# If we have a live target and it's in range, attack.
	if current_target != null and _is_target_in_range(current_target):
		if _attack_cooldown <= 0.0:
			_perform_attack(current_target)
			_attack_cooldown = data.attack_interval


func _is_target_in_range(target: UnitBase) -> bool:
	# Convert range from "tiles" to "pixels". 1 tile = HexGrid.DEFAULT_TILE_SIZE.
	# v0.0.5: was hardcoded 32.0; now follows the canonical tile size so when
	# we bump the grid (e.g. 32 → 80) attack ranges scale with the world.
	var range_px: float = float(data.attack_range) * HexGrid.DEFAULT_TILE_SIZE \
		+ data.collision_radius + target.data.collision_radius
	return distance_to_unit(target) <= range_px


func _perform_attack(target: UnitBase) -> void:
	# T101: Route through AttackResolver for melee swing / projectile / splash.
	# Falls back to instant damage if no host scene is available (headless tests).
	_resolve_battle_context()
	var resolver := AttackResolver.new(_battle_scene)
	var result: Dictionary = resolver.execute_attack(self, target)
	# T113: Trigger attack animation regardless of resolver kind (even for
	# "noop" we prefer to show a swing — but resolver only returns noop on
	# error states, so we gate on a real attack having happened).
	if result.get("kind", "noop") != "noop":
		_set_anim_state(&"attack")
		EventBus.unit_attacked.emit(self, target, result.get("damage", 0))


# ─── Movement Tick ───────────────────────────────────────────────────────────

func _tick_movement(delta: float) -> void:
	if data == null:
		return

	# No live target → stop.
	if current_target == null or not current_target.is_alive():
		velocity = Vector2.ZERO
		if _movement_ctrl != null:
			_movement_ctrl.reset()
		move_and_slide()
		_sync_anim_to_movement(delta)
		return

	# In attack range → stop and attack (combat tick handles damage).
	if _is_target_in_range(current_target):
		velocity = Vector2.ZERO
		if _movement_ctrl != null:
			_movement_ctrl.reset()
		move_and_slide()
		_sync_anim_to_movement(delta)
		return

	# Out of range → move via MovementController (path + boids if available).
	_resolve_battle_context()
	if _movement_ctrl == null:
		_movement_ctrl = MovementController.new()

	# Gather neighbours + obstacles for boids steering.
	var neighbours: Array = _gather_boids_neighbours()
	var obstacles: Array = _gather_boids_obstacles()

	# Look up battle context (may all be null on smoke tests; fallback OK).
	var tmap: TerrainMap = null
	var pathfinder: HexPathfinder = null
	var boids: BoidsSteering = null
	var world_origin: Vector2 = Vector2.ZERO
	if _battle_scene != null:
		tmap = _battle_scene.get("terrain_map") as TerrainMap
		pathfinder = _battle_scene.get("pathfinder") as HexPathfinder
		boids = _battle_scene.get("boids") as BoidsSteering
		var wo_var: Variant = _battle_scene.get("world_origin")
		if wo_var is Vector2:
			world_origin = wo_var

	velocity = _movement_ctrl.compute_velocity(
		global_position,
		velocity,
		current_target.global_position,
		float(data.move_speed),
		delta,
		tmap,
		pathfinder,
		boids,
		data.move_type,
		neighbours,
		obstacles,
		HexGrid.DEFAULT_TILE_SIZE,
		world_origin,
	)
	move_and_slide()
	_sync_anim_to_movement(delta)


## Reconcile animation state with the unit's current movement / combat state.
## Called at the end of _tick_movement (every physics tick).
##
## Rules:
##   - If the death anim is active, do nothing (terminal state).
##   - If the attack anim is mid-playback, let it finish — don't interrupt
##     it with idle/walk. Each new attack swing re-fires it from frame 0.
##   - Otherwise: |velocity| > threshold → walk; else → idle.
##
## Also updates sprite facing each tick. Takes delta so facing can ease at
## a controlled rate (UnitData.turn_rate).
func _sync_anim_to_movement(delta: float) -> void:
	if _sprite == null and _skeletal == null and _seq_rig == null:
		return
	if _anim_state == &"death":
		return
	# Don't yank attack anim mid-swing. All three renderers expose the same
	# is_playing()/get_current_animation() shape — use whichever is active.
	var attack_in_flight: bool = false
	if _anim_state == &"attack":
		if _seq_rig != null:
			attack_in_flight = bool(_seq_rig.call("is_playing")) \
				and StringName(_seq_rig.call("get_current_animation")) == &"attack"
		elif _skeletal != null:
			attack_in_flight = bool(_skeletal.call("is_playing")) \
				and StringName(_skeletal.call("get_current_animation")) == &"attack"
		elif _sprite != null:
			attack_in_flight = _sprite.is_playing() and _sprite.animation == &"attack"
	if attack_in_flight:
		_update_facing(delta)
		return
	# Threshold of 8 px/sec avoids chattering between idle/walk on micro-jitter
	# from boids steering at the destination.
	if velocity.length() > 8.0:
		_set_anim_state(&"walk")
	else:
		_set_anim_state(&"idle")
	_update_facing(delta)


## Resolve the BattleScene reference once, then cache.
## Looks up via group "battle_scene". If not found, sets the resolved flag
## anyway so we don't re-query every frame.
func _resolve_battle_context() -> void:
	if _ctx_resolved:
		return
	_ctx_resolved = true
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	_battle_scene = tree.get_first_node_in_group("battle_scene")


## Gather nearby live units for boids neighbour list.
## Limited radius keeps cost O(n) per unit but small constant.
func _gather_boids_neighbours() -> Array:
	# Without a BattleScene we can't get the unit list cheaply; return empty.
	# (UnitBase doesn't track other units globally.)
	if _battle_scene == null:
		return []
	if not _battle_scene.has_method("get_all_live_units"):
		return []
	var all_units: Array = _battle_scene.call("get_all_live_units")
	var radius: float = 140.0  # Matches BoidsSteering.DEFAULT_NEIGHBOUR_RADIUS
	var radius_sq: float = radius * radius
	var out: Array = []
	for u in all_units:
		if not (u is UnitBase):
			continue
		var other: UnitBase = u as UnitBase
		if other == self or not other.is_alive():
			continue
		var d_sq: float = global_position.distance_squared_to(other.global_position)
		if d_sq <= radius_sq:
			out.append({"pos": other.global_position, "vel": other.velocity})
	return out


## Gather static obstacles (e.g. building positions) for boids avoidance.
## M1: empty until T100.7 adds buildings to BattleScene.
func _gather_boids_obstacles() -> Array:
	return []


# ─── Ability Tick (T110) ─────────────────────────────────────────────────────

func _tick_abilities(delta: float) -> void:
	if abilities == null or abilities.size() == 0:
		return
	abilities.tick(delta)
	_auto_cast_abilities()


# ─── Minimal Auto-Cast AI (T112 demo) ────────────────────────────────────────
# Simple "cast when ready, target is valid" policy. Picks the first matching
# active ability and tries to cast it. NOT meant as the final ability AI —
# T120 战斗 UX will replace this with proper threat-based decision making.
# Keeps v0.0.3 demoable in the simulator without hand-scripted casts.

func _auto_cast_abilities() -> void:
	if abilities == null or abilities.size() == 0:
		return
	for ability_id in abilities.get_ability_ids():
		var inst: AbilityInstance = abilities.get_ability(ability_id)
		if inst == null or inst.data == null:
			continue
		# Passives are handled by their own logic (or by static aura ticking
		# in T120). Active-only here.
		if inst.data.is_passive:
			continue
		if not inst.is_ready():
			continue
		var tgt: Variant = _pick_auto_cast_target(inst.data)
		if tgt == null and inst.data.target_type not in [
				GameEnums.TargetType.SELF,
				GameEnums.TargetType.NO_TARGET,
				]:
			continue  # need a target but none available
		abilities.try_cast(ability_id, tgt)


## Pick a target appropriate for an ability's target_type. Returns null if
## no valid target found (caller should skip the cast).
func _pick_auto_cast_target(d: AbilityData) -> Variant:
	match d.target_type:
		GameEnums.TargetType.SELF, GameEnums.TargetType.NO_TARGET:
			return null  # caster-implicit; resolver handles SELF
		GameEnums.TargetType.ENEMY:
			# Use the unit's current_target if it's a live enemy in cast range.
			if current_target != null and current_target.is_alive():
				if _ability_in_cast_range(current_target, d):
					return current_target
			return null
		GameEnums.TargetType.ALLY, GameEnums.TargetType.ALLY_INCLUDING_SELF:
			# Heal lowest-HP-percent ally in cast range (or self if all healthy).
			return _find_lowest_hp_ally(d)
		_:
			return null  # GROUND_POINT / ANY_UNIT not implemented


func _ability_in_cast_range(target: UnitBase, d: AbilityData) -> bool:
	if d.cast_range <= 0:
		return true
	# 1 tile = HexGrid.DEFAULT_TILE_SIZE (matches AbilityInstance._within_cast_range_unit).
	var range_px: float = float(d.cast_range) * HexGrid.DEFAULT_TILE_SIZE
	return distance_to_unit(target) <= range_px


## Find the friendly UnitBase in cast range with the lowest HP percentage.
## Returns self if no other ally needs healing more (or includes self per type).
func _find_lowest_hp_ally(d: AbilityData) -> UnitBase:
	_resolve_battle_context()
	if _battle_scene == null:
		# No scene context (headless): just heal self if HP < max.
		if current_hp < data.max_hp \
				and d.target_type == GameEnums.TargetType.ALLY_INCLUDING_SELF:
			return self
		return null
	if not _battle_scene.has_method("get_all_live_units"):
		return null
	var units: Array = _battle_scene.call("get_all_live_units")
	var best: UnitBase = null
	var best_pct: float = 1.01  # so any non-full hp wins
	for u in units:
		if not (u is UnitBase):
			continue
		var ub: UnitBase = u as UnitBase
		if not ub.is_alive() or ub.faction != faction:
			continue
		if ub == self and d.target_type == GameEnums.TargetType.ALLY:
			continue  # exclude self for ALLY-only
		if not _ability_in_cast_range(ub, d):
			continue
		var pct: float = float(ub.current_hp) / float(ub.data.max_hp)
		if pct < best_pct and pct < 1.0:  # only heal wounded
			best_pct = pct
			best = ub
	return best


# ─── Buff Tick (T111) ────────────────────────────────────────────────────────

func _tick_buffs(delta: float) -> void:
	if buffs == null or buffs.size() == 0:
		return
	buffs.tick(delta)


# ─── Regen Tick ──────────────────────────────────────────────────────────────

func _tick_regen(delta: float) -> void:
	# MP regen (HP regen comes from buffs only per GDD).
	if data == null or data.max_mp == 0 or current_mp >= data.max_mp:
		return
	if data.mp_regen_per_sec <= 0.0:
		return

	# Accumulate fractional MP. M0: simple int truncation per tick.
	var regen: float = data.mp_regen_per_sec * delta
	if regen >= 1.0:
		current_mp = mini(data.max_mp, current_mp + int(regen))


# ─── Death ───────────────────────────────────────────────────────────────────

func _die(killer: UnitBase) -> void:
	if not is_alive_flag:
		return
	is_alive_flag = false
	velocity = Vector2.ZERO

	died.emit(killer)
	EventBus.unit_died.emit(self, killer)

	# M0: visual fade + queue_free after 1s. M1 will add corpse mechanic.
	_play_death_visual()


# ─── Visuals (placeholder) ───────────────────────────────────────────────────

func _ensure_collision_shape() -> void:
	# Add a CollisionShape2D if not already configured.
	for child in get_children():
		if child is CollisionShape2D:
			return
	var col: CollisionShape2D = CollisionShape2D.new()
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = data.collision_radius
	col.shape = shape
	add_child(col)


## Visual scale multiplier — placeholder ColorRects render this many times
## the unit's collision_radius diameter, so they're readable on a 1080-wide
## phone screen at zoom=1.0 without changing physics/pathfinding spacing.
##
## Tuning history:
##   - v0.0.1–v0.0.3: 1.0× (24–36px on screen) → 太小，看不清
##   - v0.0.3.1: 3.5× (84–126px) → 与 Honor 80 实机字号匹配
const VISUAL_SCALE: float = 3.5

## HP-bar height in screen pixels (post-VISUAL_SCALE).
const HP_BAR_HEIGHT: float = 10.0

## Pixels of vertical breathing room between body top and HP bar.
const HP_BAR_GAP: float = 6.0

## Pixels above HP bar where the unit name label sits.
const LABEL_GAP_ABOVE_HP_BAR: float = 8.0


func _ensure_visuals() -> void:
	var body_diameter: float = data.collision_radius * 2.0 * VISUAL_SCALE
	var body_radius: float = body_diameter * 0.5

	# v0.0.8: Sequence-frame atlas rig has highest priority. If atlas.json
	# is available under art/units_seq/{race}/{unit_id}/, build a
	# SeqAtlasUnitRig. Else fall through to skeletal (v0.0.6) → SpriteFrames
	# (T113) → ColorRect placeholder.
	if _try_build_seq_atlas_rig(body_diameter):
		print("[UnitBase] %s/%s rendered via SeqAtlasUnitRig (v0.0.8)"
			% [GameEnums.Race.keys()[data.race], String(data.unit_id)])
		_visual = ColorRect.new()
		_visual.size = Vector2(body_diameter * 0.7, 6.0)
		_visual.position = Vector2(-body_diameter * 0.35, body_radius - 3.0)
		_visual.color = Color(0.0, 0.0, 0.0, 0.35)
		add_child(_visual)
		_anim_state = &"idle"
		_build_hp_bar_and_label(body_diameter, body_radius)
		return

	# v0.0.6 Phase 3: Skeletal rig as fallback. If atlas.json + rig file are
	# available for this unit, build a SkeletalUnitRig.
	if _try_build_skeletal_rig(body_diameter):
		print("[UnitBase] %s/%s rendered via SkeletalUnitRig (Phase 3)"
			% [GameEnums.Race.keys()[data.race], String(data.unit_id)])
		# _try_build_skeletal_rig already added _skeletal as a child and
		# applied facing tint via modulate. We still draw a footprint
		# shadow for gameplay readability (same as the SpriteFrames path).
		_visual = ColorRect.new()
		_visual.size = Vector2(body_diameter * 0.7, 6.0)
		_visual.position = Vector2(-body_diameter * 0.35, body_radius - 3.0)
		_visual.color = Color(0.0, 0.0, 0.0, 0.35)
		add_child(_visual)
		_anim_state = &"idle"
		# Skip down to the HP bar / label section by jumping past the
		# remaining SpriteFrames + placeholder branches.
		_build_hp_bar_and_label(body_diameter, body_radius)
		return

	# T113: Try to load real sprite frames first. If the unit has art shipped
	# (all 8 v0.0.4 Iron Pact humans), we use AnimatedSprite2D. Otherwise we
	# fall back to the ColorRect placeholder so headless tests + un-arted
	# races (orc, undead) keep working.
	var frames: SpriteFrames = _try_load_sprite_frames()
	if frames != null:
		_sprite = AnimatedSprite2D.new()
		_sprite.sprite_frames = frames
		# Scale so the sprite's natural height matches body_diameter (placeholder
		# diameter). This keeps the figure roughly the size of the old debug
		# rect — physics radius, HP bar position, and Label offsets all stay
		# valid without re-tuning. Width follows uniformly (preserves aspect).
		var idle_tex: Texture2D = frames.get_frame_texture(&"idle", 0)
		if idle_tex != null and idle_tex.get_height() > 0:
			var s: float = body_diameter / float(idle_tex.get_height())
			_sprite.scale = Vector2(s, s)
		# Faction tint (subtle): tint friendly slightly blue, enemies slightly
		# red. Keeps legibility without obscuring the underlying art. modulate
		# is multiplicative so we lean light to avoid muddying the sprite.
		_sprite.modulate = _faction_tint()
		_sprite.play(&"idle")
		add_child(_sprite)
		_anim_state = &"idle"
		# A tiny ColorRect "footprint shadow" still helps gameplay readability
		# (where exactly the unit is standing on the hex). 4px tall ellipse-y
		# rect at the unit's feet.
		_visual = ColorRect.new()
		_visual.size = Vector2(body_diameter * 0.7, 6.0)
		_visual.position = Vector2(-body_diameter * 0.35, body_radius - 3.0)
		_visual.color = Color(0.0, 0.0, 0.0, 0.35)
		add_child(_visual)
	else:
		# Placeholder body (ColorRect tinted by faction, same as v0.0.3).
		_visual = ColorRect.new()
		_visual.size = Vector2(body_diameter, body_diameter)
		_visual.position = -_visual.size / 2.0
		_visual.color = _faction_color()
		add_child(_visual)

	_build_hp_bar_and_label(body_diameter, body_radius)


## Common HP bar + Label setup. Extracted so the v0.0.6 skeletal-rig branch
## (early-return) and the legacy SpriteFrames + ColorRect branches all share
## the same overlay layout — keeps gameplay UX identical regardless of how
## the unit body itself is rendered.
func _build_hp_bar_and_label(body_diameter: float, body_radius: float) -> void:
	# HP bar position: above the body.
	var hp_bar_y: float = -body_radius - HP_BAR_HEIGHT - HP_BAR_GAP

	# HP bar background.
	_hp_bar_bg = ColorRect.new()
	_hp_bar_bg.size = Vector2(body_diameter, HP_BAR_HEIGHT)
	_hp_bar_bg.position = Vector2(-body_radius, hp_bar_y)
	_hp_bar_bg.color = Color(0.1, 0.1, 0.1, 0.85)
	add_child(_hp_bar_bg)

	# HP bar fill.
	_hp_bar = ColorRect.new()
	_hp_bar.size = Vector2(body_diameter, HP_BAR_HEIGHT)
	_hp_bar.position = Vector2(-body_radius, hp_bar_y)
	_hp_bar.color = Color(0.2, 0.85, 0.2, 1.0)
	add_child(_hp_bar)

	# Unit ID label (debug). font_size scaled to be readable on 1080-wide screen.
	_label = Label.new()
	_label.text = data.display_name
	_label.position = Vector2(-body_radius, hp_bar_y - LABEL_GAP_ABOVE_HP_BAR - 24.0)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 3)
	add_child(_label)


func _update_hp_bar() -> void:
	if _hp_bar == null or data == null:
		return
	var pct: float = clampf(float(current_hp) / float(data.max_hp), 0.0, 1.0)
	var body_diameter: float = data.collision_radius * 2.0 * VISUAL_SCALE
	_hp_bar.size.x = body_diameter * pct
	# Color: green > yellow > red as HP drops.
	if pct > 0.5:
		_hp_bar.color = Color(0.2, 0.85, 0.2, 1.0)
	elif pct > 0.25:
		_hp_bar.color = Color(0.95, 0.75, 0.10, 1.0)
	else:
		_hp_bar.color = Color(0.95, 0.20, 0.20, 1.0)


## v0.0.7 T113-A — corpse hold + fade.
##
## Old (v0.0.3-v0.0.6): single self.modulate:a tween over 0.6s, queue_free.
## Problem: HP bar / label / body all faded together with no body-on-ground
## moment, and the corpse vanished too fast for the eye to register that a
## kill just happened.
##
## New (v0.0.7):
##   1. Switch to "death" anim (sticky — _set_anim_state ignores further
##      transitions once we're here, lines 862-864).
##   2. Hide HP bar background, HP bar fill, and the unit name label
##      immediately. They look wrong floating over a corpse.
##   3. Hold the body (and the footprint shadow) at full opacity for
##      CORPSE_HOLD_S so the kill reads visually.
##   4. Fade body + shadow alpha to 0 over CORPSE_FADE_S.
##   5. queue_free.
##
## We tween `self.modulate:a` for the fade phase since by step 3 the only
## still-visible children are the body (sprite/skeletal) + shadow — both
## inherit from self.modulate. Hiding the HP/label first (step 2) is what
## makes this safe.
const CORPSE_HOLD_S: float = 1.5
const CORPSE_FADE_S: float = 1.5

func _play_death_visual() -> void:
	_set_anim_state(&"death")

	# Step 2 — kill HUD elements right away. Use `visible = false` rather
	# than free, both because they're cheap to keep and because some
	# tests / debug overlays expect the nodes to still exist.
	if _hp_bar != null:
		_hp_bar.visible = false
	if _hp_bar_bg != null:
		_hp_bar_bg.visible = false
	if _label != null:
		_label.visible = false

	# Cancel any in-flight hit flash so it doesn't briefly restore the
	# body to faction tint mid-death.
	if _hit_flash_tween != null and _hit_flash_tween.is_valid():
		_hit_flash_tween.kill()
		_hit_flash_tween = null

	# Step 3+4 — hold the corpse, then fade.
	var tween: Tween = create_tween()
	tween.tween_interval(CORPSE_HOLD_S)
	tween.tween_property(self, "modulate:a", 0.0, CORPSE_FADE_S)
	tween.tween_callback(queue_free)


## v0.0.7 T113-A — short white-punch flash on the body when this unit
## takes damage. ~80 ms total: snap to flash color in 30 ms, ease back
## to faction tint in 50 ms. Multiplicative blend with faction tint
## means a friendly unit flashes pinkish, an enemy flashes whitish —
## both read as "ow!" without losing faction identity.
##
## Pre-empts itself: a new hit while a flash is still easing back will
## kill the in-flight tween and start fresh, so spam-attacks visibly
## stack.
const HIT_FLASH_RAMP_S: float = 0.03
const HIT_FLASH_RECOVER_S: float = 0.05
const HIT_FLASH_COLOR := Color(2.0, 1.6, 1.6, 1.0)  # multiplicative; >1 brightens

func _play_hit_flash() -> void:
	var body: CanvasItem = _body_node()
	if body == null:
		return
	if _hit_flash_tween != null and _hit_flash_tween.is_valid():
		_hit_flash_tween.kill()
	var base_tint: Color = _faction_tint()
	var punched: Color = base_tint * HIT_FLASH_COLOR
	# Color.* operations don't clamp; that's fine — modulate >1 is valid
	# and is precisely what makes the flash feel bright.
	_hit_flash_tween = create_tween()
	_hit_flash_tween.tween_property(body, "modulate", punched, HIT_FLASH_RAMP_S)
	_hit_flash_tween.tween_property(body, "modulate", base_tint, HIT_FLASH_RECOVER_S)


## Returns whichever node is the visible "body" for this unit:
##   - SkeletalUnitRig (Phase 3)            if present
##   - AnimatedSprite2D (T113)              else if present
##   - ColorRect placeholder (_visual)      otherwise
##
## Used by hit-flash so the modulate change scopes to just the body, not
## to self (which would also flash HP bar / label / footprint shadow).
func _body_node() -> CanvasItem:
	if _seq_rig != null and is_instance_valid(_seq_rig):
		return _seq_rig
	if _skeletal != null and is_instance_valid(_skeletal):
		return _skeletal
	if _sprite != null and is_instance_valid(_sprite):
		return _sprite
	# Fallback: the placeholder rect doubles as both body AND footprint
	# in non-art mode, so flashing it is acceptable.
	if _visual != null and is_instance_valid(_visual) \
			and _sprite == null and _skeletal == null and _seq_rig == null:
		return _visual
	return null


# ─── Sprite / Animation (T113) ──────────────────────────────────────────────

## v0.0.8 — Try to construct a SeqAtlasUnitRig for this unit. Returns true
## on success (rig built + added as child), false otherwise (caller falls
## through to the skeletal / SpriteFrames / ColorRect path).
##
## Required files (one of):
##   res://art/units_seq/{race}/{unit_id}/atlas.json + atlas.png
##
## Why this is the highest-priority path:
##   - Sequence-frame is the most-debugged 2D RTS rendering technique
##     (no per-bone stitching to misbehave).
##   - 4-direction baked frames + horizontal flip = 8-direction visuals
##     with 1/2 the AI-generation cost of authoring 8 directions.
##
## Scaling: SeqAtlasUnitRig holds frame cells of `target_height` px tall
## (default 128). UnitBase scales the rig so that `target_height` fits
## body_diameter on screen, exactly mirroring the SpriteFrames + Skeletal
## paths so HP bar / label offsets don't need re-tuning.
func _try_build_seq_atlas_rig(body_diameter: float) -> bool:
	if data == null or data.unit_id == &"":
		return false
	if data.race < 0 or data.race >= GameEnums.Race.size():
		return false
	var race_str := String(GameEnums.Race.keys()[data.race]).to_lower()
	if race_str == "" or race_str == "neutral":
		return false
	var atlas_dir := "res://art/units_seq/%s/%s" % [race_str, data.unit_id]
	var atlas_json := atlas_dir + "/atlas.json"
	var atlas_img := atlas_dir + "/atlas.png"
	if not FileAccess.file_exists(atlas_json):
		return false
	if not ResourceLoader.exists(atlas_img):
		return false

	var rig_script: GDScript = load("res://scripts/units/seq_atlas_unit_rig.gd")
	if rig_script == null:
		return false
	_seq_rig = rig_script.new()
	_seq_rig.set("atlas_json_path", atlas_json)
	_seq_rig.set("auto_play_idle", true)
	_seq_rig.modulate = _faction_tint()
	add_child(_seq_rig)

	# Match the SpriteFrames / Skeletal scaling convention. Read the rig's
	# target_height and rescale so the rendered figure ends up body_diameter
	# pixels tall.
	var atlas_data: Variant = _seq_rig.get("_atlas_data")
	if typeof(atlas_data) == TYPE_DICTIONARY:
		var anchor: Dictionary = (atlas_data as Dictionary).get("anchor", {})
		var th: float = float(anchor.get("target_height", 128.0))
		if th > 0:
			var k: float = body_diameter / th
			_seq_rig.scale *= k
	return true


## v0.0.6 Phase 3 — Try to construct a SkeletalUnitRig for this unit.
## Returns true on success (rig built + added as child), false otherwise
## (caller should fall through to SpriteFrames / ColorRect path).
##
## Required files for a unit `unit_id` of race `race`:
##   res://art/units_skeletal/{race}/{unit_id}/atlas.json
##   res://art/units_skeletal/{race}/{unit_id}/atlas_rgba.png
##   res://data/rigs/{rig_id}.json    (rig_id is hard-coded per race below)
##
## Race → rig mapping is intentional and small for now; once non-human races
## get atlases this becomes a UnitData field.
##
## Scaling: SkeletalUnitRig already applies its own target_size scale (e.g.
## 128 px tall for standard infantry). UnitBase further scales it so the
## rendered figure's height matches body_diameter — keeps physics radius
## and HP bar offsets identical to the SpriteFrames path.
func _try_build_skeletal_rig(body_diameter: float) -> bool:
	if data == null or data.unit_id == &"":
		return false
	# UnitData.race is a GameEnums.Race enum (int). Convert to the
	# directory-name string ("human", "orc", "undead", "neutral").
	if data.race < 0 or data.race >= GameEnums.Race.size():
		return false
	var race_str := String(GameEnums.Race.keys()[data.race]).to_lower()
	if race_str == "" or race_str == "neutral":
		return false
	var atlas_dir := "res://art/units_skeletal/%s/%s" % [race_str, data.unit_id]
	var atlas_json := atlas_dir + "/atlas.json"
	var atlas_img := atlas_dir + "/atlas_rgba.png"
	if not FileAccess.file_exists(atlas_json):
		# Expected case for any unit not yet authored as a Phase-3 atlas;
		# silently fall back to SpriteFrames / ColorRect.
		return false
	if not ResourceLoader.exists(atlas_img):
		return false
	# Resolve rig_id with two-tier lookup:
	#   1. Per-unit override (data/rigs/<unit_id>.json) — used by
	#      non-humanoids (catapult, gryphon, future siege/mounts) that
	#      can't share the 12-bone humanoid skeleton. The lookup key is
	#      the unit_id itself: e.g. h6_catapult ⇒ rig path
	#      data/rigs/h6_catapult.json; h7_gryphon_rider ⇒
	#      data/rigs/h7_gryphon_rider.json. If a file at that path
	#      exists, we use it without consulting the race table at all.
	#   2. Race default — humans → human_v2, orcs → orc_v1 (when it
	#      ships), etc. Hero races may share human_v2 (same body plan,
	#      scaled larger via target_size).
	# Why per-unit before race? It keeps the configuration data-driven
	# (drop a rig.json at the magic path and the unit picks it up
	# automatically) and avoids hard-coding unit_ids into UnitBase.
	var rig_id := ""
	var per_unit_rig := "res://data/rigs/%s.json" % data.unit_id
	if FileAccess.file_exists(per_unit_rig):
		rig_id = String(data.unit_id)
	else:
		match race_str:
			"human": rig_id = "human_v2"
			_: rig_id = ""
	if rig_id == "":
		return false
	var rig_path := "res://data/rigs/%s.json" % rig_id
	if not FileAccess.file_exists(rig_path):
		return false

	var rig_script: GDScript = load("res://scripts/units/skeletal_unit_rig.gd")
	if rig_script == null:
		return false
	_skeletal = rig_script.new()
	_skeletal.set("race", race_str)
	_skeletal.set("unit_id", data.unit_id)
	_skeletal.set("rig_path", rig_path)
	_skeletal.set("auto_play_idle", true)
	_skeletal.modulate = _faction_tint()
	add_child(_skeletal)

	# Match the SpriteFrames height-fit convention: rig's authored target
	# height is read from rig.json.target_size[1] but already applied as
	# the rig's own root scale. We then apply an outer Node scale so the
	# final figure is body_diameter pixels tall on screen.
	# Read rig target height directly from the loaded data (the rig.json
	# was just parsed inside SkeletalUnitRig.load_rig).
	var rig_data: Variant = _skeletal.get("_rig_data")
	if typeof(rig_data) == TYPE_DICTIONARY:
		var ts: Variant = rig_data.get("target_size", null)
		if ts is Array and ts.size() >= 2:
			var rig_h: float = float(ts[1])
			if rig_h > 0:
				var k: float = body_diameter / rig_h
				_skeletal.scale *= k
	return true


## Look up the SpriteFrames for this unit. Returns null when art is missing
## or unit_id is unset (e.g. headless FakeUnit fixtures).
func _try_load_sprite_frames() -> SpriteFrames:
	if data == null or data.unit_id == &"":
		return null
	# 1. Designer override: if data.sprite_frames was assigned in the .tres
	#    file, honour it (allows custom skins / boss variants in v0.5+).
	if data.sprite_frames != null:
		return data.sprite_frames
	# 2. Auto-build from art/units/{race}/{unit_id}_*.png at runtime.
	return _SpriteLoader.get_sprite_frames(data.unit_id, data.race)


## Subtle faction tint applied as AnimatedSprite2D.modulate. Light enough
## that the underlying art reads naturally; strong enough to disambiguate
## same-unit-on-both-sides matchups (e.g. squire vs squire) at a glance.
func _faction_tint() -> Color:
	match faction:
		GameEnums.Faction.FRIENDLY: return Color(0.85, 0.95, 1.10, 1.0)  # cool blue tint
		GameEnums.Faction.ENEMY:    return Color(1.10, 0.85, 0.85, 1.0)  # warm red tint
		_: return Color.WHITE


## Drive sprite animation transitions. Idempotent (re-calling with the same
## state is a no-op, so it's safe to call from per-frame ticks).
##
## State semantics (v0.0.8.1):
##   &"idle"   — looped breathing pose, default when no movement / no target
##   &"walk"   — looped, played whenever |velocity| > a small threshold
##   &"attack" — one-shot per swing, triggered from _perform_attack()
##   &"hit"    — one-shot, synthetic on SeqAtlasUnitRig (idle pose + flash);
##               no-op on the SkeletalUnitRig and AnimatedSprite2D paths
##               (those renderers were never given a hit animation, and
##               _play_hit_flash already provides the visual feedback)
##   &"death"  — one-shot, sticky (never transitions out). Mapped to the
##               atlas action "die" when the SeqAtlasUnitRig is active
##               (the atlas spec uses "die" as the action name).
func _set_anim_state(state: StringName) -> void:
	# All three renderers share the early-return guards.
	if _sprite == null and _skeletal == null and _seq_rig == null:
		return
	if _anim_state == &"death":
		# Death is terminal; ignore any further transitions.
		return
	# Same-state requests pass through for re-triggerable one-shots only
	# (attack & hit). idle/walk are handled by the rig's own state machine.
	if _anim_state == state and state != &"attack" and state != &"hit":
		return
	_anim_state = state

	# Sequence-frame rig takes top priority (v0.0.8.1). Its internal state
	# machine enforces the "must finish one-shot" rule, so we just forward
	# the request and trust it to do the right thing.
	if _seq_rig != null:
		# Translate UnitBase's historical "death" name to the atlas spec's
		# "die" action name. SkeletalUnitRig / AnimatedSprite2D continue
		# to use "death" because their existing assets are keyed that way.
		var rig_action: StringName = state
		if state == &"death":
			rig_action = &"die"
		_seq_rig.call("play", rig_action)
		return
	# Skeletal fallback (v0.0.6) — has no synthetic hit; ignore hit requests.
	if _skeletal != null:
		if state == &"hit":
			# Hit-flash above already provides feedback; nothing else to do.
			return
		_skeletal.call("play", state)
		return
	# AnimatedSprite2D fallback (T113) — same lack of hit animation.
	if state == &"hit":
		return
	# For attack we always restart the anim from frame 0 so each swing plays
	# in full even if we re-attack mid-frame (e.g. fast units with short
	# attack_interval like Squire 1.5s).
	if state == &"attack":
		_sprite.frame = 0
	_sprite.play(state)


## Update sprite facing based on velocity / target direction. Called from
## physics tick. Sprites are authored facing right by convention; flip_h
## flips them to face left when needed. Only applies x-axis facing — units
## don't tilt up/down because the camera angle is essentially top-down.
##
## v0.0.5: target facing (-1/+1) snaps immediately, but the visual flip is
## eased so a 180° turn takes UnitData.turn_rate degrees/sec to complete
## instead of looking like teleport-flicker. Also added a velocity deadzone
## so sub-pixel horizontal jitter no longer flips facing.
func _update_facing(delta: float) -> void:
	if _sprite == null and _skeletal == null and _seq_rig == null:
		return
	# Decide intended facing only when there's clear horizontal intent.
	var dx: float = 0.0
	if absf(velocity.x) >= FACING_VELOCITY_DEADZONE:
		dx = velocity.x
	elif current_target != null and is_instance_valid(current_target):
		dx = current_target.global_position.x - global_position.x
	if absf(dx) > 1.0:
		_facing_x = signf(dx)

	# Ease the visual facing toward the target. turn_rate is degrees/sec on
	# the original spec, but for a left/right flip we treat it as fraction-
	# per-second instead: a turn_rate of 360°/s → reach the other side in
	# ~0.5s (180° change ÷ 360°/s). Math: step = (turn_rate / 180) * dt,
	# clamped to ±1 distance per frame.
	var rate: float = data.turn_rate if data != null else 360.0
	var step: float = (rate / 180.0) * delta
	if _facing_visual < _facing_x:
		_facing_visual = minf(_facing_visual + step, _facing_x)
	elif _facing_visual > _facing_x:
		_facing_visual = maxf(_facing_visual - step, _facing_x)

	# Build a 2D facing vector for the sequence-frame rig (uses both axes —
	# it picks SE/NE/SW/NW). For the others we still only flip horizontally.
	var face_left: bool = _facing_visual < 0.0
	if _seq_rig != null:
		# Compose facing vec: x sign from _facing_visual; y sign from
		# velocity.y (or target dy). Tiny non-zero magnitude is enough.
		var dy: float = 0.0
		if absf(velocity.y) >= FACING_VELOCITY_DEADZONE:
			dy = velocity.y
		elif current_target != null and is_instance_valid(current_target):
			dy = current_target.global_position.y - global_position.y
		# We scale x by 2 so x-bias dominates near horizontal — keeps the
		# common "running sideways" case from oscillating between SE/NE.
		var fx: float = _facing_visual if absf(_facing_visual) > 0.05 else (1.0 if not face_left else -1.0)
		var vec := Vector2(fx * 2.0, dy)
		# Default to "south" half (more natural in 2.5D RTS) when target is
		# directly horizontal: dy == 0 → use small +y bias so SE/SW wins.
		if absf(vec.y) < 1.0:
			vec.y = 1.0
		_seq_rig.call("set_facing_vec", vec)
	# Skeletal: flip via scale.x negation (whole rig mirrors).
	if _skeletal != null:
		var s := _skeletal.scale
		var want_x: float = -absf(s.x) if face_left else absf(s.x)
		if s.x != want_x:
			s.x = want_x
			_skeletal.scale = s
	if _sprite != null:
		_sprite.flip_h = face_left


func _faction_color() -> Color:
	match faction:
		GameEnums.Faction.FRIENDLY: return Color(0.30, 0.55, 0.95, 1.0)  # Blue
		GameEnums.Faction.ENEMY:    return Color(0.95, 0.30, 0.30, 1.0)  # Red
		_: return Color(0.6, 0.6, 0.6, 1.0)                                # Gray


func _apply_collision_layer() -> void:
	# Per project.godot: 2=UnitFriendly, 3=UnitEnemy, 4=UnitNeutral
	# Bitmasks are 1-indexed in code (bit 1 = layer 1).
	collision_layer = 0
	collision_mask = 0
	match faction:
		GameEnums.Faction.FRIENDLY:
			set_collision_layer_value(2, true)
			set_collision_mask_value(3, true)   # See enemies
			set_collision_mask_value(4, true)   # See neutrals
			set_collision_mask_value(1, true)   # Terrain
		GameEnums.Faction.ENEMY:
			set_collision_layer_value(3, true)
			set_collision_mask_value(2, true)
			set_collision_mask_value(4, true)
			set_collision_mask_value(1, true)
		_:
			set_collision_layer_value(4, true)
			set_collision_mask_value(2, true)
			set_collision_mask_value(3, true)
			set_collision_mask_value(1, true)


func _to_string() -> String:
	var hp_str: String = "DEAD" if not is_alive_flag else "%d/%d" % [current_hp, data.max_hp if data != null else 0]
	var name_str: String = data.display_name if data != null else "?"
	return "[Unit %s hp=%s f=%s]" % [name_str, hp_str, GameEnums.Faction.keys()[faction]]
