extends GutTest
##
## Unit tests for BuffManager — per-unit buff collection + stacking authority.
## Covers all 4 same-source × 4 diff-source rule combinations from GDD §6.4.2,
## DOT/HOT auto-application, dispel filtering, control flag query, aggregate
## stat multipliers, expiration cleanup.
##
## Reference: scripts/buffs/buff_manager.gd, docs/06-combat-skills/README.md §6.4
##

const FakeUnitScript := preload("res://tests/unit/helpers/fake_unit.gd")


# ─── Fixtures ────────────────────────────────────────────────────────────────

func _make_unit() -> Node:
	var u: Node = FakeUnitScript.new()
	u.faction = 1
	u.data = FakeUnitScript.make_data()
	add_child_autofree(u)
	return u


func _make_buff(
		buff_id: String = "test_buff",
		duration: float = 5.0,
		tick_interval: float = 0.0,
		max_stacks: int = 1,
		same_rule: int = 0,        # REFRESH
		diff_rule: int = 2,        # TAKE_MAX
		primary: float = 0.0,
		secondary: float = 0.0,
		stack_cap: float = -1.0,
) -> BuffData:
	var b := BuffData.new()
	b.buff_id = StringName(buff_id)
	b.display_name = buff_id
	b.duration_sec = duration
	b.tick_interval_sec = tick_interval
	b.max_stacks = max_stacks
	b.same_source_rule = same_rule
	b.diff_source_rule = diff_rule
	b.primary_value = primary
	b.secondary_value = secondary
	b.stack_cap = stack_cap
	return b


# ─── Tests: empty state ──────────────────────────────────────────────────────

func test_default_state() -> void:
	var mgr := BuffManager.new()
	assert_eq(mgr.size(), 0)
	assert_null(mgr.owner_unit)
	assert_false(mgr.has_buff(&"anything"))
	assert_eq(mgr.tick(1.0), 0, "tick on empty returns 0 removed")


# ─── Tests: first apply ──────────────────────────────────────────────────────

func test_first_apply_creates_instance() -> void:
	var target := _make_unit()
	var mgr := BuffManager.new(target)
	var d := _make_buff("haste", 5.0)

	var inst := mgr.apply_buff(d, _make_unit())
	assert_not_null(inst)
	assert_eq(mgr.size(), 1)
	assert_true(mgr.has_buff(&"haste"))
	assert_eq(inst.stacks, 1)
	assert_eq(inst.remaining_sec, 5.0)


func test_apply_rejects_null_data() -> void:
	var mgr := BuffManager.new(_make_unit())
	var inst := mgr.apply_buff(null)
	assert_null(inst)
	assert_push_error("p_data is null")


func test_apply_rejects_empty_id() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d := BuffData.new()  # buff_id default = &""
	var inst := mgr.apply_buff(d)
	assert_null(inst)
	assert_push_error("buff_id is empty")


# ─── Tests: same-source rules ────────────────────────────────────────────────

func test_same_source_REFRESH_resets_duration() -> void:
	var target := _make_unit()
	var src := _make_unit()
	var mgr := BuffManager.new(target)
	var d := _make_buff("slow", 8.0, 0.0, 1, BuffData.SameSourceRule.REFRESH)

	mgr.apply_buff(d, src)
	mgr.tick(5.0)
	assert_eq(mgr.get_buff(&"slow").remaining_sec, 3.0)

	# Same source applies again → REFRESH.
	mgr.apply_buff(d, src)
	assert_eq(mgr.get_buff(&"slow").remaining_sec, 8.0, "refreshed to full")
	assert_eq(mgr.size(), 1, "still single instance")


func test_same_source_IGNORE_keeps_existing() -> void:
	var src := _make_unit()
	var mgr := BuffManager.new(_make_unit())
	var d := _make_buff("aura", 5.0, 0.0, 1, BuffData.SameSourceRule.IGNORE)

	var first := mgr.apply_buff(d, src)
	mgr.tick(3.0)
	var second := mgr.apply_buff(d, src)
	assert_null(second, "IGNORE returns null on re-apply")
	assert_eq(first.remaining_sec, 2.0, "original duration unchanged")


func test_same_source_REPLACE_drops_old_creates_new() -> void:
	var src := _make_unit()
	var mgr := BuffManager.new(_make_unit())
	var d := _make_buff("level_buff", 5.0, 0.0, 1, BuffData.SameSourceRule.REPLACE)

	var first := mgr.apply_buff(d, src)
	mgr.tick(2.0)
	var second := mgr.apply_buff(d, src)
	assert_not_null(second)
	assert_ne(second, first, "REPLACE creates new instance")
	assert_eq(second.remaining_sec, 5.0)
	assert_eq(mgr.size(), 1)


# ─── Tests: diff-source rules ────────────────────────────────────────────────

func test_diff_source_TAKE_MAX_keeps_strongest() -> void:
	var src1 := _make_unit()
	var src2 := _make_unit()
	var mgr := BuffManager.new(_make_unit())
	var d_weak := _make_buff("slow", 5.0, 0.0, 1, 0,
		BuffData.DiffSourceRule.TAKE_MAX, 0.30)  # 30% slow
	var d_strong := _make_buff("slow", 5.0, 0.0, 1, 0,
		BuffData.DiffSourceRule.TAKE_MAX, 0.60)  # 60% slow

	mgr.apply_buff(d_weak, src1)
	assert_eq(mgr.get_buff(&"slow").data.primary_value, 0.30)

	# Stronger from different source → replaces.
	mgr.apply_buff(d_strong, src2)
	assert_eq(mgr.size(), 1, "still single instance (TAKE_MAX)")
	assert_eq(mgr.get_buff(&"slow").data.primary_value, 0.60, "strongest kept")


func test_diff_source_TAKE_MAX_keeps_existing_if_not_stronger() -> void:
	var src1 := _make_unit()
	var src2 := _make_unit()
	var mgr := BuffManager.new(_make_unit())
	var d_strong := _make_buff("slow", 5.0, 0.0, 1, 0,
		BuffData.DiffSourceRule.TAKE_MAX, 0.60)
	var d_weak := _make_buff("slow", 5.0, 0.0, 1, 0,
		BuffData.DiffSourceRule.TAKE_MAX, 0.30)

	mgr.apply_buff(d_strong, src1)
	mgr.tick(2.0)
	mgr.apply_buff(d_weak, src2)  # weaker → ignored, but refreshes
	var b := mgr.get_buff(&"slow")
	assert_eq(b.data.primary_value, 0.60, "stronger kept")
	assert_eq(b.remaining_sec, 5.0, "duration refreshed even when weaker not applied")


func test_diff_source_STACK_ADDITIVE_increments_stacks() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d := _make_buff("armor_break", 5.0, 0.0, 5, 0,
		BuffData.DiffSourceRule.STACK_ADDITIVE, 2.0)

	mgr.apply_buff(d, _make_unit())
	assert_eq(mgr.get_buff(&"armor_break").stacks, 1)

	mgr.apply_buff(d, _make_unit())  # different source
	assert_eq(mgr.get_buff(&"armor_break").stacks, 2)
	assert_eq(mgr.get_buff(&"armor_break").effective_primary, 4.0, "2 stacks × 2.0")

	mgr.apply_buff(d, _make_unit())
	assert_eq(mgr.get_buff(&"armor_break").stacks, 3)
	assert_eq(mgr.get_buff(&"armor_break").effective_primary, 6.0)


func test_diff_source_STACK_INSTANCES_creates_separate_entries_capped() -> void:
	var mgr := BuffManager.new(_make_unit())
	# DOT max 5 stacks, each from different source.
	var d := _make_buff("burn", 10.0, 1.0, 5, 0,
		BuffData.DiffSourceRule.STACK_INSTANCES, 5.0)

	for i in range(3):
		mgr.apply_buff(d, _make_unit())
	assert_eq(mgr.get_all_buffs(&"burn").size(), 3, "3 independent instances")

	# Apply 4 more — exceeds cap of 5, FIFO drop.
	for i in range(4):
		mgr.apply_buff(d, _make_unit())
	assert_eq(mgr.get_all_buffs(&"burn").size(), 5, "capped at max_stacks")


func test_diff_source_STACK_INSTANCES_drops_oldest() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d := _make_buff("dot", 10.0, 1.0, 2, 0,
		BuffData.DiffSourceRule.STACK_INSTANCES, 3.0)

	mgr.apply_buff(d, _make_unit())
	var second := mgr.apply_buff(d, _make_unit())
	# Now full. Apply 3rd → oldest dropped, 2nd + 3rd remain.
	var third := mgr.apply_buff(d, _make_unit())
	var arr := mgr.get_all_buffs(&"dot")
	assert_eq(arr.size(), 2)
	assert_eq(arr[0], second, "oldest of remaining is the 2nd application")
	assert_eq(arr[1], third)


# ─── Tests: tick + DOT auto-application ─────────────────────────────────────

func test_dot_applies_damage_on_tick() -> void:
	var target: Node = _make_unit()
	target.current_hp = 100
	var mgr := BuffManager.new(target)
	var d := _make_buff("burn", 5.0, 1.0, 1, 0, 2, 10.0)  # TAKE_MAX
	d.category = GameEnums.BuffCategory.DOT
	d.is_debuff = true

	mgr.apply_buff(d, _make_unit())

	# 0.9s — no tick yet
	mgr.tick(0.9)
	assert_eq(target.current_hp, 100)
	# +0.2s = 1.1s total → tick fires → 10 dmg
	mgr.tick(0.2)
	assert_eq(target.current_hp, 90, "DOT: 10 damage on tick")
	assert_eq(target.damage_log.size(), 1)
	assert_eq(target.damage_log[0][0], 10)


func test_hot_heals_on_tick() -> void:
	var target: Node = _make_unit()
	target.current_hp = 50
	target.data.max_hp = 200
	var mgr := BuffManager.new(target)
	var d := _make_buff("regen", 5.0, 1.0, 1, 0, 2, 8.0)
	d.category = GameEnums.BuffCategory.HOT

	mgr.apply_buff(d, _make_unit())
	mgr.tick(1.05)
	assert_eq(target.current_hp, 58, "HOT: +8 hp on tick")


func test_tick_removes_expired_buff() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d := _make_buff("temp", 1.5)

	mgr.apply_buff(d)
	mgr.tick(1.0)
	assert_eq(mgr.size(), 1)
	mgr.tick(0.6)
	assert_eq(mgr.size(), 0, "expired buff removed")
	assert_false(mgr.has_buff(&"temp"))


func test_tick_returns_removed_count() -> void:
	var mgr := BuffManager.new(_make_unit())
	mgr.apply_buff(_make_buff("a", 1.0))
	mgr.apply_buff(_make_buff("b", 2.0))
	mgr.apply_buff(_make_buff("c", 5.0))

	var removed := mgr.tick(1.5)
	assert_eq(removed, 1, "only 'a' (1s) expired")
	removed = mgr.tick(1.0)
	assert_eq(removed, 1, "now 'b' expired")


# ─── Tests: removal & dispel ─────────────────────────────────────────────────

func test_remove_buff_drops_all_instances_of_id() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d := _make_buff("dot", 10.0, 1.0, 5, 0,
		BuffData.DiffSourceRule.STACK_INSTANCES, 3.0)
	mgr.apply_buff(d, _make_unit())
	mgr.apply_buff(d, _make_unit())
	mgr.apply_buff(d, _make_unit())
	assert_eq(mgr.get_all_buffs(&"dot").size(), 3)

	var removed := mgr.remove_buff(&"dot")
	assert_eq(removed, 3)
	assert_false(mgr.has_buff(&"dot"))


func test_dispel_all_removes_dispellable_only() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d_dispellable := _make_buff("a", 5.0)
	d_dispellable.is_dispellable = true
	var d_locked := _make_buff("b", 5.0)
	d_locked.is_dispellable = false

	mgr.apply_buff(d_dispellable)
	mgr.apply_buff(d_locked)

	var removed := mgr.dispel_all(0)
	assert_eq(removed, 1)
	assert_false(mgr.has_buff(&"a"))
	assert_true(mgr.has_buff(&"b"), "non-dispellable kept")


func test_dispel_filter_cleanse_removes_only_debuffs() -> void:
	var mgr := BuffManager.new(_make_unit())
	var buff := _make_buff("haste", 5.0)
	buff.is_debuff = false
	var debuff := _make_buff("slow", 5.0)
	debuff.is_debuff = true

	mgr.apply_buff(buff)
	mgr.apply_buff(debuff)

	mgr.dispel_all(1)  # filter=1 cleanse (debuffs only)
	assert_true(mgr.has_buff(&"haste"))
	assert_false(mgr.has_buff(&"slow"))


# ─── Tests: control flags ────────────────────────────────────────────────────

func test_has_control_flag_stuns_true() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d := _make_buff("stunned", 2.0)
	d.stuns = true
	mgr.apply_buff(d)
	assert_true(mgr.has_control_flag(&"stuns"))
	assert_false(mgr.has_control_flag(&"silences"))


func test_has_control_flag_false_when_no_buffs() -> void:
	var mgr := BuffManager.new(_make_unit())
	assert_false(mgr.has_control_flag(&"stuns"))


# ─── Tests: aggregate stat multipliers ──────────────────────────────────────

func test_get_move_speed_multiplier_combines_multiplicatively() -> void:
	var mgr := BuffManager.new(_make_unit())
	var haste := _make_buff("haste", 5.0)
	haste.move_speed_multiplier = 1.30  # +30%
	var slow := _make_buff("slow", 5.0)
	slow.move_speed_multiplier = 0.50   # -50%

	mgr.apply_buff(haste)
	mgr.apply_buff(slow)

	# 1.30 * 0.50 = 0.65
	assert_almost_eq(mgr.get_move_speed_multiplier(), 0.65, 0.001)


func test_get_armor_modifier_sums_additively() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d1 := _make_buff("a", 5.0); d1.armor_modifier = 5
	var d2 := _make_buff("b", 5.0); d2.armor_modifier = -2

	mgr.apply_buff(d1)
	mgr.apply_buff(d2)
	assert_eq(mgr.get_armor_modifier(), 3, "5 + (-2) = 3")


func test_get_hp_regen_per_sec_sums() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d1 := _make_buff("a", 5.0); d1.hp_regen_per_sec = 2.0
	var d2 := _make_buff("b", 5.0); d2.hp_regen_per_sec = 3.0

	mgr.apply_buff(d1)
	mgr.apply_buff(d2)
	assert_almost_eq(mgr.get_hp_regen_per_sec(), 5.0, 0.001)


# ─── Tests: get_total_stacks ────────────────────────────────────────────────

func test_get_total_stacks_for_additive() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d := _make_buff("ab", 5.0, 0.0, 5, 0,
		BuffData.DiffSourceRule.STACK_ADDITIVE, 1.0)
	mgr.apply_buff(d, _make_unit())
	mgr.apply_buff(d, _make_unit())
	mgr.apply_buff(d, _make_unit())
	# Single instance with stacks=3
	assert_eq(mgr.get_total_stacks(&"ab"), 3)


func test_get_total_stacks_for_instances() -> void:
	var mgr := BuffManager.new(_make_unit())
	var d := _make_buff("inst", 5.0, 0.0, 5, 0,
		BuffData.DiffSourceRule.STACK_INSTANCES, 1.0)
	mgr.apply_buff(d, _make_unit())
	mgr.apply_buff(d, _make_unit())
	# 2 instances each with stacks=1 → total = 2
	assert_eq(mgr.get_total_stacks(&"inst"), 2)
