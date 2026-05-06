extends GutTest
##
## Unit tests for BuffInstance — runtime instance of a buff/debuff.
## Covers construction, refresh, add_stack, tick (duration + periodic),
## expiration, effective value computation per stacking rule.
##
## Reference: scripts/buffs/buff_instance.gd
##

const FakeUnitScript := preload("res://tests/unit/helpers/fake_unit.gd")


# ─── Fixtures ────────────────────────────────────────────────────────────────

func _make_unit() -> Node:
	var u: Node = FakeUnitScript.new()
	u.faction = 1
	u.data = FakeUnitScript.make_data()
	add_child_autofree(u)
	return u


func _make_buff_data(
		buff_id: String = "test_buff",
		duration: float = 5.0,
		tick_interval: float = 0.0,
		max_stacks: int = 1,
		diff_rule: int = 2,  # TAKE_MAX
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
	b.diff_source_rule = diff_rule
	b.primary_value = primary
	b.secondary_value = secondary
	b.stack_cap = stack_cap
	return b


# ─── Tests: construction ─────────────────────────────────────────────────────

func test_default_state() -> void:
	var bi := BuffInstance.new()
	assert_null(bi.data)
	assert_null(bi.target)
	assert_null(bi.source)
	assert_eq(bi.stacks, 1)
	assert_eq(bi.remaining_sec, 0.0)
	assert_true(bi.is_expired(), "no data → expired")


func test_constructor_binds_target_source_and_initial_state() -> void:
	var target := _make_unit()
	var source := _make_unit()
	var d := _make_buff_data("haste", 8.0)

	var bi := BuffInstance.new(d, target, source)
	assert_eq(bi.data, d)
	assert_eq(bi.get_target(), target)
	assert_eq(bi.get_source(), source)
	assert_eq(bi.remaining_sec, 8.0, "remaining initialized to duration")
	assert_eq(bi.stacks, 1)
	assert_false(bi.is_expired())


func test_permanent_buff_remaining_is_negative() -> void:
	var target := _make_unit()
	var d := _make_buff_data("aura_perma", -1.0)
	var bi := BuffInstance.new(d, target, null)
	assert_true(bi.is_permanent())
	assert_false(bi.is_expired(), "permanent never expires")


# ─── Tests: refresh ──────────────────────────────────────────────────────────

func test_refresh_resets_remaining_to_full() -> void:
	var d := _make_buff_data("slow", 10.0)
	var bi := BuffInstance.new(d, _make_unit(), null)
	bi.tick(7.0)
	assert_eq(bi.remaining_sec, 3.0)
	bi.refresh()
	assert_eq(bi.remaining_sec, 10.0, "refresh resets to full duration")


# ─── Tests: stack management ─────────────────────────────────────────────────

func test_add_stack_below_cap() -> void:
	var d := _make_buff_data("dot", 5.0, 1.0, 5, BuffData.DiffSourceRule.STACK_INSTANCES, 10.0)
	var bi := BuffInstance.new(d, _make_unit(), null)
	assert_eq(bi.stacks, 1)
	assert_true(bi.add_stack())
	assert_eq(bi.stacks, 2)
	assert_true(bi.add_stack())
	assert_eq(bi.stacks, 3)


func test_add_stack_at_cap_returns_false_but_refreshes() -> void:
	var d := _make_buff_data("dot", 5.0, 1.0, 2)
	var bi := BuffInstance.new(d, _make_unit(), null)
	bi.add_stack()  # 2 → at cap
	bi.tick(3.0)
	var pre := bi.remaining_sec
	assert_eq(pre, 2.0)

	var added := bi.add_stack()
	assert_false(added, "at cap returns false")
	assert_eq(bi.stacks, 2, "stacks unchanged at cap")
	assert_eq(bi.remaining_sec, 5.0, "duration refreshed even at cap")


func test_set_stacks_clamps() -> void:
	var d := _make_buff_data("test", 5.0, 0.0, 3)
	var bi := BuffInstance.new(d, _make_unit(), null)
	bi.set_stacks(99)
	assert_eq(bi.stacks, 3, "clamps to max_stacks")
	bi.set_stacks(0)
	assert_eq(bi.stacks, 1, "clamps to min 1")


# ─── Tests: effective value (per diff_source_rule) ──────────────────────────

func test_effective_value_additive_scales_with_stacks() -> void:
	var d := _make_buff_data("armor_break", 5.0, 0.0, 5,
		BuffData.DiffSourceRule.STACK_ADDITIVE, 2.0, 1.0)
	var bi := BuffInstance.new(d, _make_unit(), null)
	assert_eq(bi.effective_primary, 2.0, "1 stack × 2.0")
	bi.add_stack()
	assert_eq(bi.effective_primary, 4.0, "2 stacks × 2.0")
	bi.add_stack()
	assert_eq(bi.effective_primary, 6.0, "3 stacks × 2.0")


func test_effective_value_additive_respects_cap() -> void:
	var d := _make_buff_data("amplify", 5.0, 0.0, 10,
		BuffData.DiffSourceRule.STACK_ADDITIVE, 0.15, 0.0, 0.50)  # cap 50%
	var bi := BuffInstance.new(d, _make_unit(), null)
	bi.set_stacks(5)  # 5 × 0.15 = 0.75, but cap is 0.50
	assert_eq(bi.effective_primary, 0.50, "capped at stack_cap")


func test_effective_value_take_max_does_not_scale() -> void:
	var d := _make_buff_data("slow", 5.0, 0.0, 1,
		BuffData.DiffSourceRule.TAKE_MAX, 0.5)
	var bi := BuffInstance.new(d, _make_unit(), null)
	# TAKE_MAX never multi-stacks; effective stays at base.
	assert_eq(bi.effective_primary, 0.5)


# ─── Tests: tick (duration countdown) ────────────────────────────────────────

func test_tick_decrements_remaining() -> void:
	var d := _make_buff_data("test", 10.0)
	var bi := BuffInstance.new(d, _make_unit(), null)
	bi.tick(3.5)
	assert_eq(bi.remaining_sec, 6.5)


func test_tick_clamps_at_zero() -> void:
	var d := _make_buff_data("test", 5.0)
	var bi := BuffInstance.new(d, _make_unit(), null)
	bi.tick(99.0)
	assert_eq(bi.remaining_sec, 0.0, "no negative remaining")
	assert_true(bi.is_expired())


func test_permanent_buff_does_not_decrement() -> void:
	var d := _make_buff_data("aura", -1.0)
	var bi := BuffInstance.new(d, _make_unit(), null)
	bi.tick(100.0)
	assert_eq(bi.remaining_sec, -1.0, "permanent unchanged")
	assert_false(bi.is_expired())


# ─── Tests: tick (periodic firing) ───────────────────────────────────────────

func test_tick_returns_false_when_no_interval() -> void:
	var d := _make_buff_data("non_ticking", 10.0, 0.0)
	var bi := BuffInstance.new(d, _make_unit(), null)
	assert_false(bi.tick(1.0), "no periodic tick when interval=0")


func test_tick_fires_at_interval() -> void:
	var d := _make_buff_data("dot", 10.0, 1.0)  # tick every 1s
	var bi := BuffInstance.new(d, _make_unit(), null)

	# 0.4s — no tick
	assert_false(bi.tick(0.4))
	# Cumulative 0.9s — no tick
	assert_false(bi.tick(0.5))
	# Cumulative 1.1s — tick fires
	assert_true(bi.tick(0.2))
	# Cumulative 0.1s post-fire — no tick yet
	assert_false(bi.tick(0.5))


func test_tick_fires_on_permanent_aura_with_interval() -> void:
	# Permanent buff with periodic firing (e.g. healing aura).
	var d := _make_buff_data("heal_aura", -1.0, 2.0)
	var bi := BuffInstance.new(d, _make_unit(), null)

	assert_false(bi.tick(1.0))
	assert_true(bi.tick(1.5), "fires at >= 2s accumulated")
	# Permanent doesn't expire.
	assert_false(bi.is_expired())


# ─── Tests: source matching ──────────────────────────────────────────────────

func test_has_same_source_when_identical() -> void:
	var src := _make_unit()
	var d := _make_buff_data("test", 5.0)
	var bi := BuffInstance.new(d, _make_unit(), src)
	assert_true(bi.has_same_source(src))


func test_has_same_source_false_for_different_source() -> void:
	var src1 := _make_unit()
	var src2 := _make_unit()
	var d := _make_buff_data("test", 5.0)
	var bi := BuffInstance.new(d, _make_unit(), src1)
	assert_false(bi.has_same_source(src2))


func test_has_same_source_both_null() -> void:
	var d := _make_buff_data("env", 5.0)
	var bi := BuffInstance.new(d, _make_unit(), null)
	assert_true(bi.has_same_source(null), "both null = same source (e.g. env)")
