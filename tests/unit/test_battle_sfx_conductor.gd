extends GutTest
##
## Unit tests for BattleSfxConductor (v0.0.20 T133).
##
## Conductor is the instance class that subscribes to EventBus and
## pushes routed SFX paths into AudioManager.play_sfx. We test:
##   - Construction: inspector starts in clean state.
##   - Direct dispatch: test_dispatch_* helpers feed the routing path
##     without needing a real EventBus emit cycle.
##   - Throttling integration: rapid same-path dispatches collapse
##     into one play_count tick.
##   - Empty-path skip: route_battle_ended('draw') returns "", which
##     must NOT increment play_count.
##
## We don't assert AudioManager actually played anything — that
## requires audio resource files which the audio sub-team will ship
## later. Conductor's job is to get the right path to the right
## function call; AudioManager's silent-fail handles missing files
## (verified separately in audio_manager.gd line 120-122).

const ConductorScript: GDScript = preload(
	"res://scripts/audio/battle_sfx_conductor.gd"
)
const RouterScript: GDScript = preload(
	"res://scripts/audio/battle_sfx_router.gd"
)


func _make_conductor() -> Node:
	var c: Node = ConductorScript.new()
	add_child_autofree(c)
	return c


# ─── Initial State ───────────────────────────────────────────────────


func test_conductor_starts_with_clean_inspector():
	var c := _make_conductor()
	var inspector: Dictionary = c.get_inspector()
	assert_eq(String(inspector["last_routed_path"]), "",
		"no events dispatched yet -> last_routed_path is empty")
	assert_eq(String(inspector["last_played_path"]), "",
		"no events dispatched yet -> last_played_path is empty")
	assert_eq(int(inspector["play_count"]), 0,
		"play_count starts at zero")
	var times: Dictionary = inspector["last_play_times"]
	assert_eq(times.size(), 0,
		"no play history at construction time")


# ─── Direct Dispatch ─────────────────────────────────────────────────


func test_dispatch_unit_damaged_routes_and_plays():
	var c := _make_conductor()
	c.test_dispatch_unit_damaged(50)  # medium tier
	var inspector: Dictionary = c.get_inspector()
	assert_eq(String(inspector["last_routed_path"]),
		RouterScript.SFX_HIT_MEDIUM,
		"medium-tier damage routes to medium hit SFX")
	assert_eq(String(inspector["last_played_path"]),
		RouterScript.SFX_HIT_MEDIUM,
		"medium-tier damage actually plays")
	assert_eq(int(inspector["play_count"]), 1,
		"one play registered")


func test_dispatch_unit_died_plays_death_sfx():
	var c := _make_conductor()
	c.test_dispatch_unit_died()
	var inspector: Dictionary = c.get_inspector()
	assert_eq(String(inspector["last_routed_path"]),
		RouterScript.SFX_UNIT_DEATH)
	assert_eq(int(inspector["play_count"]), 1)


func test_dispatch_battle_ended_victory_plays_victory_sfx():
	var c := _make_conductor()
	c.test_dispatch_battle_ended("victory")
	var inspector: Dictionary = c.get_inspector()
	assert_eq(String(inspector["last_played_path"]),
		RouterScript.SFX_BATTLE_VICTORY)
	assert_eq(int(inspector["play_count"]), 1)


func test_dispatch_battle_ended_defeat_plays_defeat_sfx():
	var c := _make_conductor()
	c.test_dispatch_battle_ended("defeat")
	var inspector: Dictionary = c.get_inspector()
	assert_eq(String(inspector["last_played_path"]),
		RouterScript.SFX_BATTLE_DEFEAT)


# ─── Empty-Path Skip ─────────────────────────────────────────────────


func test_zero_damage_does_not_count_as_play():
	# amount=0 routes to "" -> Conductor must NOT bump play_count
	# (would inflate audio metrics + pollute last_play_times).
	var c := _make_conductor()
	c.test_dispatch_unit_damaged(0)
	var inspector: Dictionary = c.get_inspector()
	assert_eq(String(inspector["last_routed_path"]), "",
		"zero damage routes to empty string")
	assert_eq(int(inspector["play_count"]), 0,
		"zero damage must not bump play_count")
	assert_eq(int((inspector["last_play_times"] as Dictionary).size()), 0,
		"empty path must not be added to last_play_times dict")


func test_unknown_victor_does_not_count_as_play():
	# Future-proofing: a 'draw' result mustn't inflate audio metrics.
	var c := _make_conductor()
	c.test_dispatch_battle_ended("draw")
	var inspector: Dictionary = c.get_inspector()
	assert_eq(String(inspector["last_routed_path"]), "",
		"unknown victor routes to empty")
	assert_eq(int(inspector["play_count"]), 0,
		"unknown victor must not play any SFX")


# ─── Throttling ──────────────────────────────────────────────────────


func test_repeat_same_event_throttled_within_window():
	# Two unit_damaged events for the same tier within 50ms must
	# collapse to ONE play, not two. This is the core T133 reason
	# for throttling — busy 8v8 fights fire 20+ damage events per
	# second; without throttling that's a cymbal crash.
	var c := _make_conductor()
	c.test_dispatch_unit_damaged(50)
	c.test_dispatch_unit_damaged(50)  # immediate replay
	var inspector: Dictionary = c.get_inspector()
	assert_eq(int(inspector["play_count"]), 1,
		"two same-tier hits within throttle window -> one play")


func test_different_tiers_dont_throttle_each_other():
	# Light + medium hits in rapid succession both play — they're
	# different SFX paths and have independent throttle buckets.
	var c := _make_conductor()
	c.test_dispatch_unit_damaged(15)   # light
	c.test_dispatch_unit_damaged(50)   # medium
	c.test_dispatch_unit_damaged(120)  # heavy
	var inspector: Dictionary = c.get_inspector()
	assert_eq(int(inspector["play_count"]), 3,
		"three different tiers -> three plays")


func test_last_play_times_only_records_played_paths():
	# Throttled / empty-path events must NOT pollute last_play_times.
	var c := _make_conductor()
	c.test_dispatch_unit_damaged(50)  # plays -> records
	c.test_dispatch_unit_damaged(50)  # throttled -> does NOT update
	c.test_dispatch_unit_damaged(0)   # empty -> does NOT add
	var times: Dictionary = c.get_inspector()["last_play_times"]
	assert_eq(int(times.size()), 1,
		"only the first play registers in last_play_times "
		+ "(throttled + empty events skip)")
	assert_true(
		times.has(RouterScript.SFX_HIT_MEDIUM),
		"the medium-hit path is the only one recorded"
	)
