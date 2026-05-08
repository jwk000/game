#!/usr/bin/env python3
"""
gen_tech_t1.py - Generates the 5 T1 human research .tres files (M2 T250).

References:
  docs/02-base-camp/dev-plan-m2.md §4 T250
  docs/04-tech-tree/README.md §4.3 (human T1 tree)

The 5 T1 techs (per dev-plan T250 spec, line 515-521):
  1. t1_iron_weapons     - infantry attack +10%
  2. t1_steel_armor      - infantry armor +2
  3. t1_advanced_archery - archer range +1
  4. t1_priest_training  - unlocks h3_field_priest at sanctuary
  5. t1_arcane_studies   - unlocks h4_sorceress at sanctuary

All 5 are hold_level >= 4 (per GDD §4.1: "T1 城堡 Lv.4 + 研究所 Lv.1 解锁").
Cost / time bucket per GDD §4.6 ("T1: 5-15 min, 500-2000 gold, 200-1000 wood").

Usage:
  python3 scripts/gen_tech_t1.py

Output:
  resources/tech/human/t1_iron_weapons.tres
  resources/tech/human/t1_steel_armor.tres
  resources/tech/human/t1_advanced_archery.tres
  resources/tech/human/t1_priest_training.tres
  resources/tech/human/t1_arcane_studies.tres
"""

import hashlib
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parent.parent
TECH_DIR = ROOT / "resources" / "tech" / "human"
SCRIPT_PATH = "res://scripts/tech/tech_data.gd"
SCRIPT_UID = "uid://cgupe1npwfkx8"

# Race enum (GameEnums.Race): NEUTRAL=0, HUMAN=1, ORC=2, UNDEAD=3
RACE_HUMAN = 1


def stable_uid(seed: str) -> str:
    h = hashlib.sha1(seed.encode("utf-8")).hexdigest()[:12]
    return f"uid://t250_{h}"


def i32_array(vals: List[int]) -> str:
    return "PackedInt32Array(" + ", ".join(str(v) for v in vals) + ")"


def f32_array(vals: List[float]) -> str:
    return "PackedFloat32Array(" + ", ".join(f"{v:g}" for v in vals) + ")"


def serialize_value(v: Any) -> str:
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        # Godot .tres requires explicit float syntax: "1.0" not "1".
        return f"{v:g}" if "." in f"{v:g}" or "e" in f"{v:g}" else f"{v:.1f}"
    if isinstance(v, str):
        esc = v.replace("\\", "\\\\").replace('"', '\\"')
        return f'"{esc}"'
    if isinstance(v, list):
        return "[" + ", ".join(serialize_value(x) for x in v) + "]"
    if isinstance(v, dict):
        items = ", ".join(f'"{k}": {serialize_value(val)}' for k, val in v.items())
        return "{" + items + "}"
    raise ValueError(f"Cannot serialize value of type {type(v)}: {v!r}")


@dataclass
class Tech:
    tech_id: str
    display_name: str
    description: str
    requires_hold_level: int = 4
    prerequisite_tech_ids: List[str] = field(default_factory=list)
    researched_at: str = "research_lab"
    max_level: int = 1
    cost_gold_per_level: List[int] = field(default_factory=lambda: [500])
    cost_wood_per_level: List[int] = field(default_factory=lambda: [200])
    research_time_sec_per_level: List[float] = field(default_factory=lambda: [300.0])  # 5 min
    effects_per_level: List[Dict[str, Any]] = field(default_factory=list)

    def render_tres(self) -> str:
        uid = stable_uid(self.tech_id)
        effects_serialized = serialize_value(self.effects_per_level)
        # Godot's typed array (Array[Dictionary]) requires this wrapper at the .tres top-level.
        effects_typed = f"Array[Dictionary]({effects_serialized})"
        return f"""[gd_resource type="Resource" script_class="TechData" load_steps=2 format=3 uid="{uid}"]

[ext_resource type="Script" uid="{SCRIPT_UID}" path="{SCRIPT_PATH}" id="1_tech_script"]

[resource]
script = ExtResource("1_tech_script")
tech_id = &"{self.tech_id}"
display_name = "{self.display_name}"
description = "{self.description}"
race = {RACE_HUMAN}
icon = null
requires_hold_level = {self.requires_hold_level}
prerequisite_techs = []
researched_at = &"{self.researched_at}"
max_level = {self.max_level}
cost_gold_per_level = {i32_array(self.cost_gold_per_level)}
cost_wood_per_level = {i32_array(self.cost_wood_per_level)}
research_time_sec_per_level = {f32_array(self.research_time_sec_per_level)}
effects_per_level = {effects_typed}
metadata/_custom_type_script = "{SCRIPT_UID}"
"""


TECHS: List[Tech] = [
    Tech(
        tech_id="t1_iron_weapons",
        display_name="Iron Weapons",
        description="All human infantry deal +10% attack damage.",
        cost_gold_per_level=[500],
        cost_wood_per_level=[200],
        research_time_sec_per_level=[300.0],  # 5 min
        effects_per_level=[
            {
                "type": "unit_attack_pct",
                "target": "human_infantry",
                "value": 0.10,
            },
        ],
    ),
    Tech(
        tech_id="t1_steel_armor",
        display_name="Steel Armor",
        description="All human infantry gain +2 armor.",
        cost_gold_per_level=[700],
        cost_wood_per_level=[300],
        research_time_sec_per_level=[420.0],  # 7 min
        effects_per_level=[
            {
                "type": "unit_armor_flat",
                "target": "human_infantry",
                "value": 2,
            },
        ],
    ),
    Tech(
        tech_id="t1_advanced_archery",
        display_name="Advanced Archery",
        description="Longbowmen gain +1 attack range.",
        cost_gold_per_level=[800],
        cost_wood_per_level=[400],
        research_time_sec_per_level=[480.0],  # 8 min
        effects_per_level=[
            {
                "type": "unit_range_flat",
                "target": "human_archers",
                "value": 1,
            },
        ],
    ),
    Tech(
        tech_id="t1_priest_training",
        display_name="Priest Training",
        description="Unlocks Field Priest training at the Arcane Sanctum.",
        cost_gold_per_level=[1200],
        cost_wood_per_level=[600],
        research_time_sec_per_level=[600.0],  # 10 min
        effects_per_level=[
            {
                "type": "unlock_unit",
                "unit_id": "h3_field_priest",
            },
        ],
    ),
    Tech(
        tech_id="t1_arcane_studies",
        display_name="Arcane Studies",
        description="Unlocks Sorceress training at the Arcane Sanctum.",
        cost_gold_per_level=[1500],
        cost_wood_per_level=[800],
        research_time_sec_per_level=[720.0],  # 12 min
        effects_per_level=[
            {
                "type": "unlock_unit",
                "unit_id": "h4_sorceress",
            },
        ],
    ),
]


def main() -> None:
    TECH_DIR.mkdir(parents=True, exist_ok=True)
    written: List[Path] = []
    for tech in TECHS:
        path = TECH_DIR / f"{tech.tech_id}.tres"
        path.write_text(tech.render_tres(), encoding="utf-8")
        written.append(path)
        print(f"  wrote {path.relative_to(ROOT)}")
    print(f"\n[gen_tech_t1] Generated {len(written)} T1 human tech .tres files.")


if __name__ == "__main__":
    main()
