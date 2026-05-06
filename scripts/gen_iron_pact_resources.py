#!/usr/bin/env python3
"""
gen_iron_pact_resources.py - Generates v0.0.3 ability and buff .tres files.

T112: Per docs/06-combat-skills/README.md §6.4.5, generate 13 buff_*.tres +
13 ability_*.tres for Iron Pact human race.

After running this script, also regenerate Godot's import cache
(or run the editor once) so the new resources are picked up.

Usage:
  python3 scripts/gen_iron_pact_resources.py

Output:
  resources/buffs/<buff_id>.tres        × 13
  resources/abilities/iron_pact/<ability_id>.tres × 13
"""

import hashlib
import os
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, List, Optional

ROOT = Path(__file__).resolve().parent.parent
BUFF_DIR = ROOT / "resources" / "buffs"
ABILITY_DIR = ROOT / "resources" / "abilities" / "iron_pact"

# Enum aliases (must match scripts/core/game_enums.gd / scripts/buffs/buff_data.gd /
# scripts/abilities/ability_data.gd at the time of generation):
# BuffCategory: HASTE=0 SLOW=1 STUN=2 SILENCE=3 AMPLIFY=4 ARMOR_BREAK=5
#               DOT=6 HOT=7 SHIELD=8 INVULN=9 STEALTH=10 BUFF_GENERIC=99
# SameSourceRule: REFRESH=0 IGNORE=1 REPLACE=2
# DiffSourceRule: STACK_ADDITIVE=0 STACK_MULTIPLICATIVE=1 TAKE_MAX=2 STACK_INSTANCES=3
# AbilitySlot: UNIT_SPECIAL=0 HERO_Q=1 HERO_W=2 HERO_E=3 HERO_R=4
# TargetType: SELF=0 ALLY=1 ALLY_INCLUDING_SELF=2 ENEMY=3 ANY_UNIT=4
#             GROUND_POINT=5 NO_TARGET=6


def stable_uid(seed: str) -> str:
    """Generate a deterministic Godot UID from a seed string.

    Godot UIDs are base32-style, 12 hex digits work fine and won't collide
    given the small set we generate.
    """
    h = hashlib.sha1(seed.encode("utf-8")).hexdigest()[:12]
    return f"uid://t112_{h}"


def f32_array(vals: List[float]) -> str:
    return "PackedFloat32Array(" + ", ".join(f"{v:g}" for v in vals) + ")"


def i32_array(vals: List[int]) -> str:
    return "PackedInt32Array(" + ", ".join(str(v) for v in vals) + ")"


@dataclass
class Buff:
    buff_id: str
    display_name: str
    description: str
    category: int
    duration_sec: float = 5.0
    tick_interval_sec: float = 0.0
    max_stacks: int = 1
    same_source_rule: int = 0  # REFRESH
    diff_source_rule: int = 2  # TAKE_MAX
    primary_value: float = 0.0
    secondary_value: float = 0.0
    stack_cap: float = -1.0
    move_speed_multiplier: float = 1.0
    attack_speed_multiplier: float = 1.0
    damage_dealt_multiplier: float = 1.0
    damage_taken_multiplier: float = 1.0
    armor_modifier: int = 0
    hp_regen_per_sec: float = 0.0
    stuns: bool = False
    silences: bool = False
    roots: bool = False
    disarms: bool = False
    grants_invuln: bool = False
    grants_magic_immune: bool = False
    grants_stealth: bool = False
    is_dispellable: bool = True
    is_debuff: bool = False


@dataclass
class Ability:
    ability_id: str
    display_name: str
    description: str
    slot: int = 0  # UNIT_SPECIAL
    max_level: int = 1
    unlock_at_hero_level: int = 1
    mp_cost: List[int] = field(default_factory=lambda: [0])
    cooldown_sec: List[float] = field(default_factory=lambda: [0.0])
    cast_range: int = 0
    target_type: int = 6  # NO_TARGET
    aoe_radius: float = 0.0
    cast_time: float = 0.0
    primary_value: List[float] = field(default_factory=lambda: [0.0])
    secondary_value: List[float] = field(default_factory=lambda: [0.0])
    duration_sec: List[float] = field(default_factory=lambda: [0.0])
    applies_buffs: List[str] = field(default_factory=list)  # buff_ids
    is_passive: bool = False
    is_aura: bool = False
    aura_radius: float = 0.0
    move_while_casting: bool = True
    ignores_magic_immune: bool = False


# ─── BUFF DEFINITIONS (per GDD §6.4.5 buff table) ───────────────────────────

BUFFS: List[Buff] = [
    # 1
    Buff("buff_charge_speed", "冲锋·急速",
         "银甲骑士冲锋时的临时加速。",
         category=0,  # HASTE
         duration_sec=1.5,
         move_speed_multiplier=1.5,
         diff_source_rule=2),  # TAKE_MAX
    # 2
    Buff("buff_charge_first_strike", "冲锋·首击",
         "首次攻击时附加 +30 真实伤害（一次性，标记位）。",
         category=4,  # AMPLIFY
         duration_sec=1.5,
         max_stacks=1,
         same_source_rule=1,  # IGNORE
         primary_value=30.0),
    # 3
    Buff("debuff_slow_arcane", "奥术·减速",
         "女巫释放的减速法术，移速 ×0.6。",
         category=1,  # SLOW
         duration_sec=8.0,
         move_speed_multiplier=0.6,
         diff_source_rule=2,
         is_debuff=True),
    # 4
    Buff("debuff_stun_storm_hammer", "风暴之锤·眩晕",
         "狮鹫骑士技能造成的眩晕控制。",
         category=2,  # STUN
         duration_sec=2.0,
         stuns=True,
         diff_source_rule=2,
         is_debuff=True),
    # 5
    Buff("aura_holy_protection", "圣盾光环",
         "圣骑士长光环：受到伤害 ×0.85（5 格半径）。",
         category=8,  # SHIELD (close enough; "Reduction" not a separate enum)
         duration_sec=-1.0,  # permanent (aura)
         damage_taken_multiplier=0.85,
         diff_source_rule=2,
         is_dispellable=False),  # auras can't be dispelled
    # 6
    Buff("aura_devotion", "虔诚光环",
         "Duke 光环：+1/+2/+3 护甲（按等级，5 格半径）。占位 +2 写入 .tres，运行时按英雄等级覆盖。",
         category=99,  # BUFF_GENERIC (armor flat-add doesn't fit existing categories)
         duration_sec=-1.0,
         armor_modifier=2,
         diff_source_rule=2,
         is_dispellable=False),
    # 7
    Buff("buff_divine_shield", "神圣之盾",
         "Duke 技能：完全免疫所有伤害，期间无法攻击。5/8/12s（按等级）。占位 8s。",
         category=9,  # INVULN
         duration_sec=8.0,
         grants_invuln=True,
         disarms=True,  # cannot attack while sheltered
         diff_source_rule=2),
    # 8
    Buff("buff_lightning_shield", "闪电护盾",
         "Magus 技能：每秒对 1 格内敌人造成 30 法术伤害。",
         category=6,  # DOT (technically an aura DoT; close enough)
         duration_sec=15.0,
         tick_interval_sec=1.0,
         primary_value=30.0,
         same_source_rule=0),  # REFRESH
    # 9
    Buff("passive_spell_empower", "强化法术",
         "Magus 被动：法伤 ×1.1/×1.2/×1.3（按等级）。占位 ×1.2。",
         category=99,
         duration_sec=-1.0,
         damage_dealt_multiplier=1.2,
         is_dispellable=False),
    # 10
    Buff("debuff_tempest_storm", "暴风雨·持续伤害",
         "Magus 终极：5 格圆形 AoE 内每秒 60 伤害，可叠加（不同来源）。",
         category=6,  # DOT
         duration_sec=8.0,
         tick_interval_sec=1.0,
         max_stacks=5,
         primary_value=60.0,
         diff_source_rule=3,  # STACK_INSTANCES
         is_debuff=True),
    # 11
    Buff("buff_dispel_immunity_marker", "反魔法盾·标记",
         "通用：免疫法术 5-12s。占位 8s；上层（药水/技能）按需 set_duration。",
         category=99,
         duration_sec=8.0,
         grants_magic_immune=True),
    # 12
    Buff("buff_potion_cleanse_marker", "解控药水·标记",
         "通用：单局 1 次，瞬时移除 debuff。无持续期，纯标记 buff_id 用于触发逻辑。",
         category=99,
         duration_sec=0.1,  # tick once and gone
         is_dispellable=False),
    # 13
    Buff("buff_death_immunity", "死亡免疫",
         "稀有装备：阵亡时回 1 HP，单局 1 次。永久存在，被消耗后由代码移除。",
         category=99,
         duration_sec=-1.0,
         is_dispellable=False),
]


# ─── ABILITY DEFINITIONS (per GDD §6.4.5 ability table) ─────────────────────

ABILITIES: List[Ability] = [
    # 1 — H3 Field Priest
    Ability("priest_heal", "治疗",
            "战地牧师对单个友军施放治疗。",
            slot=0, max_level=1,
            mp_cost=[50],
            cooldown_sec=[8.0],
            cast_range=4,
            target_type=2,  # ALLY_INCLUDING_SELF
            primary_value=[120.0]),  # heal amount
    # 2 — H4 Sorceress
    Ability("sorceress_slow", "减速术",
            "女巫对单个敌军施放减速。",
            slot=0, max_level=1,
            mp_cost=[60],
            cooldown_sec=[12.0],
            cast_range=5,
            target_type=3,  # ENEMY
            duration_sec=[8.0],
            applies_buffs=["debuff_slow_arcane"]),
    # 3 — H5 Silver Knight (passive on engage)
    Ability("silver_knight_charge", "冲锋",
            "银甲骑士开战触发：1.5s 内移速 ×1.5，首击附加 +30 伤害。",
            slot=0, max_level=1,
            is_passive=True,
            mp_cost=[0],
            cooldown_sec=[0.0],
            applies_buffs=["buff_charge_speed", "buff_charge_first_strike"]),
    # 4 — H7 Gryphon Rider
    Ability("gryphon_storm_hammer", "风暴之锤",
            "狮鹫骑士单体爆发：高伤 + 2s 眩晕。",
            slot=0, max_level=1,
            mp_cost=[80],
            cooldown_sec=[30.0],
            cast_range=4,
            target_type=3,  # ENEMY
            primary_value=[200.0],  # damage
            duration_sec=[2.0],
            applies_buffs=["debuff_stun_storm_hammer"]),
    # 5 — H8 Crusader Captain (passive aura)
    Ability("crusader_holy_aura", "圣盾光环",
            "圣骑士长被动光环：5 格内友军受伤 ×0.85。",
            slot=0, max_level=1,
            is_passive=True,
            is_aura=True,
            aura_radius=5.0,
            applies_buffs=["aura_holy_protection"]),
    # 6 — Duke Q (hero, T104 will attach)
    Ability("duke_holy_light", "圣光术",
            "Duke 单体治疗（同时对亡灵造成伤害，逻辑由 T104 处理）。",
            slot=1,  # HERO_Q
            max_level=3,
            unlock_at_hero_level=1,
            mp_cost=[55, 65, 75],
            cooldown_sec=[8.0, 8.0, 8.0],
            cast_range=4,
            target_type=2,
            primary_value=[200.0, 350.0, 500.0]),
    # 7 — Duke W (hero, passive aura)
    Ability("duke_devotion_aura", "虔诚光环",
            "Duke 被动光环：5 格内友军 +1/+2/+3 护甲（按等级）。",
            slot=2,  # HERO_W
            max_level=3,
            is_passive=True,
            is_aura=True,
            aura_radius=5.0,
            applies_buffs=["aura_devotion"]),
    # 8 — Duke E
    Ability("duke_divine_shield", "神圣之盾",
            "Duke 自身：5/8/12s 完全免疫伤害，期间无法攻击。",
            slot=3,  # HERO_E
            max_level=3,
            mp_cost=[75, 75, 75],
            cooldown_sec=[35.0, 35.0, 35.0],
            cast_range=0,
            target_type=0,  # SELF
            duration_sec=[5.0, 8.0, 12.0],
            applies_buffs=["buff_divine_shield"]),
    # 9 — Duke R (ultimate)
    Ability("duke_resurrection", "复活术",
            "Duke 终极：复活近期阵亡的友军单位。详细逻辑由 T104 实现。",
            slot=4,  # HERO_R
            max_level=1,
            unlock_at_hero_level=6,
            mp_cost=[250],
            cooldown_sec=[240.0],
            cast_range=5,
            target_type=5,  # GROUND_POINT (search radius for corpses)
            aoe_radius=3.0),
    # 10 — Magus Q
    Ability("magus_chain_lightning", "连锁闪电",
            "Magus 多目标弹射：主目标 + 至多 4 跳，每次衰减 25%。",
            slot=1,  # HERO_Q
            max_level=3,
            mp_cost=[75, 75, 75],
            cooldown_sec=[9.0, 9.0, 9.0],
            cast_range=6,
            target_type=3,  # ENEMY
            primary_value=[100.0, 175.0, 250.0],   # main damage
            secondary_value=[4, 4, 4]),            # max chains
    # 11 — Magus W
    Ability("magus_lightning_shield", "闪电护盾",
            "Magus 自身或友军：1 格半径每秒 30 法伤 × 15s。",
            slot=2,
            max_level=3,
            mp_cost=[50, 50, 50],
            cooldown_sec=[8.0, 8.0, 8.0],
            cast_range=2,
            target_type=2,  # ALLY_INCLUDING_SELF
            duration_sec=[15.0, 15.0, 15.0],
            applies_buffs=["buff_lightning_shield"]),
    # 12 — Magus E (passive)
    Ability("magus_spell_empower", "强化法术",
            "Magus 被动：法伤 ×1.1/×1.2/×1.3（按等级）。",
            slot=3,
            max_level=3,
            is_passive=True,
            applies_buffs=["passive_spell_empower"]),
    # 13 — Magus R (ultimate)
    Ability("magus_tempest", "暴风雨",
            "Magus 终极：5 格圆 AoE，每秒 60 伤害 × 8s。可与队友效果叠加（不同来源）。",
            slot=4,
            max_level=1,
            unlock_at_hero_level=6,
            mp_cost=[200],
            cooldown_sec=[200.0],
            cast_range=8,
            target_type=5,  # GROUND_POINT
            aoe_radius=5.0,
            duration_sec=[8.0],
            applies_buffs=["debuff_tempest_storm"]),
]


# ─── .tres Renderers ────────────────────────────────────────────────────────

def render_buff_tres(b: Buff) -> str:
    uid = stable_uid(f"buff::{b.buff_id}")
    return f"""[gd_resource type="Resource" script_class="BuffData" load_steps=2 format=3 uid="{uid}"]

[ext_resource type="Script" path="res://scripts/buffs/buff_data.gd" id="1_buff_data"]

[resource]
script = ExtResource("1_buff_data")
buff_id = &"{b.buff_id}"
display_name = "{b.display_name}"
description = "{b.description}"
category = {b.category}
duration_sec = {b.duration_sec:g}
tick_interval_sec = {b.tick_interval_sec:g}
max_stacks = {b.max_stacks}
same_source_rule = {b.same_source_rule}
diff_source_rule = {b.diff_source_rule}
primary_value = {b.primary_value:g}
secondary_value = {b.secondary_value:g}
stack_cap = {b.stack_cap:g}
move_speed_multiplier = {b.move_speed_multiplier:g}
attack_speed_multiplier = {b.attack_speed_multiplier:g}
damage_dealt_multiplier = {b.damage_dealt_multiplier:g}
damage_taken_multiplier = {b.damage_taken_multiplier:g}
armor_modifier = {b.armor_modifier}
hp_regen_per_sec = {b.hp_regen_per_sec:g}
stuns = {str(b.stuns).lower()}
silences = {str(b.silences).lower()}
roots = {str(b.roots).lower()}
disarms = {str(b.disarms).lower()}
grants_invuln = {str(b.grants_invuln).lower()}
grants_magic_immune = {str(b.grants_magic_immune).lower()}
grants_stealth = {str(b.grants_stealth).lower()}
is_dispellable = {str(b.is_dispellable).lower()}
is_debuff = {str(b.is_debuff).lower()}
"""


def render_ability_tres(a: Ability, buff_ext_resources: Dict[str, str]) -> str:
    """Render an ability .tres. buff_ext_resources maps buff_id → resource path."""
    uid = stable_uid(f"ability::{a.ability_id}")

    ext_lines: List[str] = [
        '[ext_resource type="Script" path="res://scripts/abilities/ability_data.gd" id="1_ability_data"]'
    ]
    sub_resources: List[str] = []  # not used (we use ExtResource for buffs instead)
    buff_refs: List[str] = []

    # Build ext_resource lines for each applied buff.
    for i, buff_id in enumerate(a.applies_buffs):
        ext_id = f"2_buff_{i}"
        buff_path = buff_ext_resources[buff_id]
        ext_lines.append(
            f'[ext_resource type="Resource" path="{buff_path}" id="{ext_id}"]'
        )
        buff_refs.append(f'ExtResource("{ext_id}")')

    load_steps = len(ext_lines) + 1
    header = (
        f'[gd_resource type="Resource" script_class="AbilityData" '
        f'load_steps={load_steps} format=3 uid="{uid}"]\n\n'
    )
    ext_section = "\n".join(ext_lines) + "\n\n"

    applies_buffs_str = "[" + ", ".join(buff_refs) + "]"

    return (
        header
        + ext_section
        + f"""[resource]
script = ExtResource("1_ability_data")
ability_id = &"{a.ability_id}"
display_name = "{a.display_name}"
description = "{a.description}"
slot = {a.slot}
max_level = {a.max_level}
unlock_at_hero_level = {a.unlock_at_hero_level}
mp_cost = {i32_array(a.mp_cost)}
cooldown_sec = {f32_array(a.cooldown_sec)}
cast_range = {a.cast_range}
target_type = {a.target_type}
aoe_radius = {a.aoe_radius:g}
cast_time = {a.cast_time:g}
primary_value = {f32_array(a.primary_value)}
secondary_value = {f32_array(a.secondary_value)}
duration_sec = {f32_array(a.duration_sec)}
applies_buffs = {applies_buffs_str}
is_passive = {str(a.is_passive).lower()}
is_aura = {str(a.is_aura).lower()}
aura_radius = {a.aura_radius:g}
move_while_casting = {str(a.move_while_casting).lower()}
ignores_magic_immune = {str(a.ignores_magic_immune).lower()}
"""
    )


# ─── Main ───────────────────────────────────────────────────────────────────

def main() -> int:
    BUFF_DIR.mkdir(parents=True, exist_ok=True)
    ABILITY_DIR.mkdir(parents=True, exist_ok=True)

    # Validate uniqueness.
    buff_ids = [b.buff_id for b in BUFFS]
    ability_ids = [a.ability_id for a in ABILITIES]
    assert len(set(buff_ids)) == len(buff_ids), f"Duplicate buff_id: {buff_ids}"
    assert len(set(ability_ids)) == len(ability_ids), f"Duplicate ability_id: {ability_ids}"

    # Step 1: write all buff .tres and build path map for ability ext_resources.
    buff_paths: Dict[str, str] = {}
    for b in BUFFS:
        path = BUFF_DIR / f"{b.buff_id}.tres"
        path.write_text(render_buff_tres(b), encoding="utf-8")
        buff_paths[b.buff_id] = f"res://resources/buffs/{b.buff_id}.tres"
        print(f"  buff:    {path.relative_to(ROOT)}")

    # Step 2: validate that every ability's referenced buff exists.
    for a in ABILITIES:
        for buff_id in a.applies_buffs:
            if buff_id not in buff_paths:
                print(f"ERROR: ability '{a.ability_id}' references unknown buff '{buff_id}'",
                      file=sys.stderr)
                return 1

    # Step 3: write all ability .tres.
    for a in ABILITIES:
        path = ABILITY_DIR / f"{a.ability_id}.tres"
        path.write_text(render_ability_tres(a, buff_paths), encoding="utf-8")
        print(f"  ability: {path.relative_to(ROOT)}")

    print(f"\nGenerated {len(BUFFS)} buffs + {len(ABILITIES)} abilities.")
    print("Run 'godot --headless --import' to refresh the import cache.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
