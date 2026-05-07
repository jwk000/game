#!/usr/bin/env python3
"""v0.0.8.1 — Generate per-unit sequence-frame atlas with hardened consistency.

What changed vs v0.0.8:
  - Action set now {idle, walk, attack, die}; hit is SYNTHETIC (no AI frames).
  - Loop actions (walk) get their last frame mechanically copied from frame 0
    so first/last frames are pixel-identical.
  - Each frame's prompt now includes a "delta from previous frame" clause to
    keep AI from treating every frame as an independent pose.
  - Default model is tencent/gpt-image-2 (medium) — gpt-image-2 was observed
    to hold character identity (armor color, weapon, helmet shape) far more
    reliably than gemini-3.1-flash on attack/die mid-pose frames.
  - atlas.json schema bumped to version 2 (synthetic hit block, etc.).

Pipeline (each stage independently runnable via --stages):

  1. generate   AI-author the 34 raw PNGs per unit (idle×2 + walk×5 +
                attack×6 + die×4) × (se, ne).
  2. derive     Mechanically derive walk_*_5 = walk_*_0 (loop closure).
  3. process    White→alpha, trim, scale-to-fit, place in 128×128 cell.
  4. pack       Stitch cells into atlas.png + write atlas.json (with hit
                synthetic block).

Run examples:

    # Full pipeline for one unit:
    tools/art/gen_unit_sequence_atlas.py --unit h1_squire

    # Re-pack only after manual touch-ups:
    tools/art/gen_unit_sequence_atlas.py --unit h1_squire \\
        --stages derive,process,pack

    # Force regen of a specific action:
    tools/art/gen_unit_sequence_atlas.py --unit h1_squire \\
        --only-action walk --force
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

try:
    from PIL import Image
except ImportError:
    sys.stderr.write("ERROR: Pillow not installed (`pip install pillow`)\n")
    sys.exit(2)

# ─── Configuration ────────────────────────────────────────────────────────────
REPO = Path(__file__).resolve().parents[2]
SEQ_ROOT = REPO / "art/units_seq"

# Default image-generation model. tencent/gpt-image-2 holds character identity
# far better than gemini-3.1-flash on the multi-frame action sequences this
# tool produces; the cost is ~10-15 s per frame vs gemini's ~3 s.
GEN_MODEL = "tencent/gpt-image-2"
GEN_QUALITY = "medium"     # gpt-image-2 sweet spot per animal-mediakit recommendation
QA_MODEL = "gemini/gemini-3.1-flash-lite-preview"

# Atlas geometry — must match docs/03-units-races/units-sequence-atlas-spec.md §6
ATLAS_SIZE = 2048
CELL_SIZE = 128
GRID_W = ATLAS_SIZE // CELL_SIZE   # 16
GRID_H = ATLAS_SIZE // CELL_SIZE   # 16
CELL_PADDING = 4

# Per-action fps (used by the runtime; written into atlas.json)
ACTION_FPS = {"idle": 4, "walk": 10, "attack": 10, "die": 6}
ACTION_LOOP = {"idle": True, "walk": True, "attack": False, "die": False}

# How many frames the AI must produce per (action, dir). Note walk: 5 not 6
# — the 6th frame is mechanically copied from frame 0 to close the loop.
AI_FRAME_COUNTS = {"idle": 2, "walk": 5, "attack": 6, "die": 4}
# How many frames end up in the atlas per (action, dir). walk: 6.
ATLAS_FRAME_COUNTS = {"idle": 2, "walk": 6, "attack": 6, "die": 4}
# Loop-closure rules: which extra atlas frame is a copy of which AI-authored
# frame. Empty for non-looping actions.
LOOP_COPY_RULES = {
    "walk": [(5, 0)],     # walk_*_5 = walk_*_0
}

# attack: which frame is the impact moment
ATTACK_HIT_FRAME = 3

# Synthetic actions — not AI-authored; runtime synthesises them at play time
SYNTHETIC_ACTIONS = {
    "hit": {
        "loop": False,
        "fps": 6,
        "duration": 0.5,
        "synthetic_kind": "idle_freeze_with_flash",
    },
}

DIRS_AUTHORED = ["se", "ne"]
DIRS_ALL = ["se", "ne", "sw", "nw"]
DIR_MIRROR = {"sw": "se", "nw": "ne"}
DIR_PROMPT = {
    # Strong, redundant constraints: gpt-image-2 was observed to flip
    # to FRONT_LEFT or BACK_LEFT for ~25% of attack/die frames in the
    # first pass. The repetition + forbidden-list below is intentional —
    # it consistently bumps the model into the correct orientation.
    "se": (
        "VIEW DIRECTION (CRITICAL — this controls the entire frame): "
        "FRONT-RIGHT view. The CAMERA is positioned to the upper-LEFT of the "
        "character. Therefore: the character's FACE and FRONT TORSO are "
        "visible. The character's body is angled so they are looking toward "
        "the LOWER-RIGHT of the canvas (4-5 o'clock direction). "
        "DO NOT generate a FRONT-LEFT view (where the character looks toward "
        "the lower-LEFT). DO NOT mirror this. Top-down isometric 45° "
        "perspective."
    ),
    "ne": (
        "VIEW DIRECTION (CRITICAL — this controls the entire frame): "
        "BACK-RIGHT view. The CAMERA is positioned to the lower-LEFT of the "
        "character. Therefore: the character's BACK (back of head, back of "
        "torso, back of armor) is what we see. The FACE MUST NOT BE VISIBLE. "
        "The character's body is angled toward the UPPER-RIGHT of the "
        "canvas (1-2 o'clock direction), AWAY from the camera. We see the "
        "back of the helmet and the back/right side of the body. "
        "DO NOT show the character's face. DO NOT show the front of their "
        "torso. DO NOT generate a FRONT view. DO NOT generate a BACK-LEFT "
        "view. Top-down isometric 45° perspective."
    ),
}

# Default anchor — foot at horizontal centre, ~5/6 down the cell
DEFAULT_FOOT_NORM = (0.5, 0.86)
FOOT_NORM_OVERRIDE = {
    "h5_silver_knight": (0.5, 0.88),
    "h7_gryphon_rider": (0.5, 0.78),
    "h6_catapult":      (0.5, 0.82),
}

# ─── Style + character identity ──────────────────────────────────────────────
STYLE_PREAMBLE = (
    "2D pixel art, 32-bit retro game aesthetic, ~32-color palette, 2px clean "
    "outlines, no anti-aliasing. Top-down isometric 45° perspective. Single "
    "45° upper-left light source. "
    "Iron Pact Human Kingdom style: steel armor, royal blue cloth, "
    "silver-white highlights, medieval knight aesthetic. "
    "EXACT 3-heads-tall chibi proportion (large head, short body, short legs). "
    "Character occupies 60-70% of the canvas height, vertically centered."
)

BG_INSTRUCTION = (
    "PURE PLAIN WHITE BACKGROUND (RGB 255,255,255), completely flat solid "
    "white, no pattern, no shadow on background, no checkerboard, no "
    "gradient. Single character isolated and centered on plain white "
    "background, no other figures, no scenery, no border, no text overlays."
)

# Per-unit identity description. These strings appear VERBATIM in EVERY frame
# prompt for that unit — so any palette/silhouette detail you want enforced
# across all 34 frames belongs here.
UNITS = {
    "h1_squire": (
        "An Iron Pact human SQUIRE: 3-heads-tall chibi boy. "
        "ROUNDED BROWN LEATHER HELMET (no visor, exposes the face). "
        "BROWN LEATHER BREASTPLATE over a worn BLUE TUNIC. "
        "ROYAL BLUE CLOTH WAIST WRAP (key recognition feature) hanging from "
        "belt to mid-thigh. "
        "BROWN LEATHER BOOTS, BROWN BELT. "
        "SILVER METAL PAULDRONS (shoulder armor) — small, rectangular. "
        "Wields a SHORT STRAIGHT SILVER-BLADED SWORD with brown hilt in his "
        "RIGHT HAND (always — never the left hand) — single-handed, blade "
        "~70% of the character's height. The LEFT HAND is empty (no shield "
        "in this base squire variant). "
        "Color palette MUST be: leather brown #8B6F47, royal blue #4A90E2, "
        "steel silver #C0C0C0, skin tone #F5C9A8."
    ),
    "h2_longbow": (
        "An Iron Pact human LONGBOW ARCHER: 3-heads-tall chibi. "
        "DARK BROWN HOODED TUNIC with hood DOWN exposing brown hair. "
        "Prominent ROYAL BLUE TABARD with light-cream cloth crest on the "
        "chest. BROWN LEATHER BRACERS and KNEE GUARDS. "
        "Small SILVER PAULDRONS. "
        "Holds a BROWN RECURVE LONGBOW (taller than the character), "
        "QUIVER OF ARROWS slung on the back. "
        "Color palette: dark brown #5C4A3E, royal blue #4A90E2, leather "
        "tan #B89070, steel silver #C0C0C0."
    ),
    "h3_field_priest": (
        "An Iron Pact human FIELD PRIEST: 3-heads-tall chibi female. "
        "SILVER ARMOR OVER WHITE ROBES with blue and gold trim. "
        "Prominent GOLD CROSS EMBLEM on chest. "
        "Short brown hair, no helmet. "
        "Holds a WOODEN STAFF topped with a glowing BLUE CRYSTAL in one "
        "hand. "
        "Color palette: ivory white #F5F5DC, royal blue #4A90E2, gold "
        "#E8B453, glowing crystal blue #87CEEB."
    ),
    "h4_sorceress": (
        "An Iron Pact human SORCERESS: 3-heads-tall chibi female. "
        "DEEP BLUE ROBES with silver cord trim. "
        "WIDE-BRIMMED BLUE WIZARD HAT with a small white feather. "
        "Long blue hair flowing behind. "
        "Carries a TWISTED WOODEN STAFF crowned with a glowing SIX-SIDED "
        "BLUE CRYSTAL. "
        "Color palette: midnight blue #1E3A5F, silver #C0C0C0, ice "
        "blue #87CEEB, fair skin #FFE4B5."
    ),
    "h5_silver_knight": (
        "An Iron Pact human SILVER KNIGHT mounted on a brown warhorse. "
        "Knight wears FULL SILVER PLATE ARMOR with closed visor helmet, "
        "ROYAL BLUE SURCOAT and matching BLUE CAPE. Wields a one-handed "
        "sword and carries a kite shield with silver cross emblem. "
        "Brown warhorse with ROYAL BLUE CAPARISON (cloth covering). "
        "Mounted unit, larger silhouette than infantry. "
        "Color palette: bright silver #E5E5E5, royal blue #4A90E2, brown "
        "horse #8B5A3C."
    ),
    "h6_catapult": (
        "An Iron Pact SIEGE CATAPULT (no humans visible). "
        "Brown wooden wheeled frame reinforced with dark grey iron bands. "
        "Visible gear-and-rope mechanism on the side. Single throwing "
        "arm ending in a small scoop. ROYAL BLUE PENNANT with white "
        "heraldic lion attached to the back. Two large brown wooden "
        "wheels. "
        "Color palette: oak brown #8B6F47, dark iron grey #4A4A4A, royal "
        "blue pennant #4A90E2."
    ),
    "h7_gryphon_rider": (
        "An Iron Pact human GRYPHON RIDER. Knight in SILVER PLATE with "
        "BLUE SURCOAT and blue helmet plume, wields a blue-and-silver "
        "lance. Mounted on a majestic GRYPHON with brown fur, white "
        "eagle head, orange beak, large brown-feathered wings spread "
        "slightly. SILVER BARDING with blue cloth and kingdom symbol "
        "covering the gryphon's chest. Flying mount, large silhouette. "
        "Color palette: silver #E5E5E5, royal blue #4A90E2, brown gryphon "
        "fur #8B5A3C, white feathers #F5F5F0, orange beak #E8943A."
    ),
    "h8_crusader_captain": (
        "An Iron Pact human CRUSADER CAPTAIN, 3-heads-tall chibi but "
        "noticeably TALLER than other infantry. Heavy SILVER-AND-GOLD "
        "PLATE ARMOR. White surcoat bearing a prominent RED CROSS. "
        "Full-face helmet with WHITE FEATHER PLUME on top. "
        "Wields a large WAR HAMMER with glowing golden head. "
        "Color palette: bright silver #E5E5E5, accent gold #E8B453, "
        "royal blue #4A90E2, white surcoat #F5F5F0, blood red cross "
        "#B22222."
    ),
}

# ─── Pose tables ─────────────────────────────────────────────────────────────
# Each entry is (pose_description, delta_from_prev). delta_from_prev is empty
# for frame 0 of each action — the first frame has no predecessor to refer to.

ACTION_POSES = {
    "idle": [
        # idle frame 0: neutral standing
        ("Standing in a NEUTRAL READY POSE: feet shoulder-width apart, "
         "weight evenly on both feet, head facing forward, weapon held at "
         "the right side (point downward, blade NOT raised), left arm "
         "relaxed by the side, shoulders LEVEL, calm and watchful "
         "expression. Body upright, no lean.",
         ""),
        # idle frame 1: subtle breathing — chest slightly raised, shoulders
        # almost imperceptibly higher
        ("EXACT SAME pose as idle frame 0 BUT with a subtle breathing "
         "motion: chest is slightly more raised, shoulders are 1-2 pixels "
         "higher (in a 96-pixel-tall character that's a tiny breath), the "
         "head bobs up by 1 pixel. Everything else (foot position, arm "
         "position, weapon angle, facial expression) IDENTICAL to frame 0.",
         "Minimal change — just an inhale. If the pixel art ratio doesn't "
         "permit visible breathing motion, raise the shoulder line by 1 "
         "pixel and keep the rest pixel-identical."),
    ],
    "walk": [
        # walk frame 0 = "passing pose" (feet roughly together)
        ("Walking PASSING POSE: both feet are nearly together at the "
         "centerline, the right foot has just lifted off the ground and "
         "is starting to swing forward, the left foot is planted flat, "
         "body weight is centered. Right arm is mid-swing forward, left "
         "arm mid-swing back. Slight forward body lean (5-10 degrees). "
         "Weapon held at the side, slightly trailing behind.",
         ""),
        # walk frame 1: right foot lifted, knee bent
        ("Walking RIGHT-LEG-LIFTED pose: the right foot is lifted off the "
         "ground with knee bent at ~90°, the right thigh is parallel to "
         "the ground, the left foot remains planted flat. The body's "
         "weight has shifted slightly onto the left foot. Right arm has "
         "swung further forward, left arm further back. Body still leans "
         "slightly forward.",
         "Compared to frame 0: the right foot lifted higher (knee bent "
         "more), arms swing has progressed by ~30%. Helmet, armor, weapon "
         "design IDENTICAL."),
        # walk frame 2: right foot reaching forward
        ("Walking RIGHT-FOOT-FORWARD-EXTENDED pose: the right leg has "
         "extended forward, foot heel about to strike the ground, the "
         "knee straightening. The left foot is still planted, body "
         "weight starting to transfer forward. Right arm at peak "
         "forward swing, left arm at peak backward swing.",
         "Compared to frame 1: the right leg extended forward and is now "
         "about to land. Arms reach the peak of their swing arc."),
        # walk frame 3: contralateral pose — left foot lifting
        ("Walking LEFT-LEG-LIFTED pose: now the LEFT foot is lifted off "
         "the ground (knee bent 90°), left thigh parallel to ground. "
         "Right foot is now planted flat (the previous step has landed). "
         "Body weight on the right foot. Left arm has swung forward, "
         "right arm swung back.",
         "Compared to frame 2: feet have alternated — what the right "
         "leg did in frame 1, the LEFT leg now does in frame 3. Mirror "
         "the limb action."),
        # walk frame 4: left foot reaching forward
        ("Walking LEFT-FOOT-FORWARD-EXTENDED pose: the left leg has "
         "extended forward, heel about to strike ground, knee "
         "straightening. Right foot still planted, weight transferring. "
         "Left arm at peak forward, right arm peak back.",
         "Compared to frame 3: the left leg now in the position that the "
         "right leg occupied in frame 2. Arms swing inverted."),
        # walk frame 5 IS NOT GENERATED (mechanical copy of frame 0)
        # We never run the AI for walk frame 5 — see LOOP_COPY_RULES.
    ],
    "attack": [
        # attack 0: windup start
        ("Attack frame 0/6 — WINDUP START: weight shifting back onto the "
         "back foot, the body coiling, knees bending slightly. Sword arm "
         "starting to draw the blade BACK and slightly UPWARD toward the "
         "right shoulder. Free arm slightly raised for balance. Head "
         "still facing forward at the target.",
         ""),
        # attack 1: windup peak
        ("Attack frame 1/6 — WINDUP PEAK: sword is now AT MAXIMUM WINDUP "
         "behind/above the right shoulder, arm fully cocked back. Torso "
         "twisted away (right shoulder pulled back). Weight fully on the "
         "back foot. Front foot planted firmly. Maximum body tension.",
         "Compared to frame 0: the sword has fully retracted to the "
         "windup peak, the torso fully twisted. This is the moment "
         "before swinging. No new objects appear."),
        # attack 2: swing midway
        ("Attack frame 2/6 — SWING MIDWAY: sword is now SWINGING FORWARD "
         "through the air at roughly head height, arm extending. Body "
         "weight transferring to the front foot. Torso starting to "
         "untwist (right shoulder coming forward). Motion lines may "
         "appear behind the blade.",
         "Compared to frame 1: the arm has UNWOUND ~40-50% of the swing "
         "arc. The sword is now between the windup and impact points."),
        # attack 3: IMPACT
        ("Attack frame 3/6 — IMPACT MOMENT: sword has reached the front "
         "of the swing, arm FULLY EXTENDED forward, blade at the strike "
         "point (in front and slightly to the right of the character's "
         "torso). Body weight fully on the front foot, body leaning "
         "forward. Strong impact lines around the blade tip. Maximum "
         "extension.",
         "Compared to frame 2: the sword has completed the swing arc, "
         "arm now fully extended forward. Bright impact lines or sparks "
         "around the blade tip."),
        # attack 4: follow-through
        ("Attack frame 4/6 — FOLLOW-THROUGH: sword has swung past the "
         "impact point and is now coming down/across to the left side. "
         "Arm continuing the motion. Body still leaning forward but "
         "starting to rebalance. Still on the front foot.",
         "Compared to frame 3: the sword has continued PAST the strike "
         "point, swinging across to the lower-left of the body. Body "
         "starting to recover from the lean."),
        # attack 5: recovery
        ("Attack frame 5/6 — RECOVERY: sword being pulled back toward "
         "the right side (the IDLE READY POSITION). Arm relaxing, body "
         "returning to balanced stance with weight redistributing to "
         "both feet. Almost back to the idle pose.",
         "Compared to frame 4: the sword has been retracted toward the "
         "right side. The character is almost back to the idle frame 0 "
         "stance — feet shoulder-width, weapon at the side."),
    ],
    "die": [
        # die 0: taking the killing blow
        ("Die frame 0/4 — STAGGERING from a fatal blow: body recoiling "
         "BACKWARD, head tilted back slightly, weapon arm dropping "
         "(sword pointing toward the ground). One foot starting to give "
         "out. Pained expression.",
         ""),
        # die 1: knees buckling
        ("Die frame 1/4 — KNEES BUCKLING: the character is now "
         "collapsing FORWARD AND DOWN, knees bent and going to the "
         "ground, body angled diagonally. The sword is FALLING out of "
         "the hand. One arm reaching out / down to brace.",
         "Compared to frame 0: the character is now mid-collapse, "
         "noticeably lower in the canvas. The sword has visibly "
         "separated from the hand."),
        # die 2: sprawled mid-fall
        ("Die frame 2/4 — MID-FALL ON THE GROUND: body sprawled "
         "diagonally on the ground, hitting the dirt, limbs splayed. "
         "Sword on the ground beside the body. Body horizontal-ish "
         "(70-90% laid out flat). Eyes closed or slack.",
         "Compared to frame 1: the body has reached the ground and is "
         "now lying mostly horizontal. The sword is on the ground "
         "separate from the hand."),
        # die 3: fully fallen
        ("Die frame 3/4 — FULLY FALLEN, FINAL POSE: character is lying "
         "FLAT on the ground, body sprawled out, eyes closed, completely "
         "still. Sword on the ground beside the body. Defeated. This is "
         "the rest pose that will hold for ~1 second before fade-out.",
         "Compared to frame 2: the body has fully settled onto the "
         "ground. No motion. Final defeated pose."),
    ],
}

# Catapult overrides — mechanical, no walking, attack = firing
CATAPULT_POSES = {
    "idle": [
        ("Catapult AT REST: throwing arm in lowered loaded position, "
         "wheels still, banner drooping slightly.",
         ""),
        ("Catapult AT REST with subtle wind motion: identical to idle "
         "frame 0 but the banner moves slightly in the wind.",
         "Just the banner moves; everything else identical."),
    ],
    "walk": [
        ("Catapult ROLLING FORWARD: wheels at rotation 0°, frame stable.",
         ""),
        ("Catapult rolling: wheels rotated ~72°, slight forward tilt.",
         "Wheels rotated 72° from frame 0."),
        ("Catapult rolling: wheels rotated ~144°, banner starting to "
         "stream back.",
         "Wheels rotated 144°; banner streams more."),
        ("Catapult rolling: wheels rotated ~216°, banner streaming.",
         "Wheels rotated 216°."),
        ("Catapult rolling: wheels rotated ~288°, almost back to start.",
         "Wheels rotated 288°."),
    ],
    "attack": [
        ("Catapult firing WINDUP START: throwing arm being cranked back, "
         "ropes tensioning.",
         ""),
        ("Catapult firing WINDUP PEAK: throwing arm fully cocked back at "
         "max tension, payload visible in scoop.",
         "Compared to frame 0: arm fully cocked back, full tension."),
        ("Catapult firing RELEASE: throwing arm whipping forward, ropes "
         "snapping, payload launching from scoop.",
         "Compared to frame 1: arm has snapped forward, payload released."),
        ("Catapult firing IMPACT (peak forward swing): throwing arm at "
         "max forward, payload airborne above and forward, dust kicking "
         "up. Motion lines.",
         "Compared to frame 2: arm at peak forward, payload visible "
         "airborne."),
        ("Catapult firing FOLLOW-THROUGH: throwing arm at max forward, "
         "ropes slack, smoke trailing from frame.",
         "Compared to frame 3: arm holding forward, smoke trailing."),
        ("Catapult firing RECOVERY: throwing arm slowly returning down "
         "to loading position.",
         "Compared to frame 4: arm returning toward rest position."),
    ],
    "die": [
        ("Catapult DEATH frame 0: first damage, wheel snapping, frame "
         "wobbling.",
         ""),
        ("Catapult DEATH frame 1: frame collapsing diagonally, beams "
         "splitting, banner falling.",
         "Compared to frame 0: frame visibly collapsed."),
        ("Catapult DEATH frame 2: fully collapsed wreckage, throwing "
         "arm snapped, smoke wisps.",
         "Compared to frame 1: now a wreck, smoke rising."),
        ("Catapult DEATH frame 3: final wreckage on ground, charred "
         "wood, broken wheels, settled smoke.",
         "Compared to frame 2: wreckage fully settled, smoke thinning."),
    ],
}

# Mounted-unit die override (knight + horse, gryphon + rider)
MOUNTED_DIE_POSES = [
    ("Mounted DIE frame 0: mount stumbling forward, rider pitching "
     "forward, weapon arm dropping.",
     ""),
    ("Mounted DIE frame 1: mount's legs buckling, rider falling off "
     "to the side.",
     "Compared to frame 0: mount collapsing, rider falling off."),
    ("Mounted DIE frame 2: mount mid-collapse onto its side, rider "
     "sprawled near the ground.",
     "Compared to frame 1: both mount and rider on the ground."),
    ("Mounted DIE frame 3: mount lying on its side fully, rider "
     "sprawled on the ground beside the mount, weapon dropped. "
     "Final pose.",
     "Compared to frame 2: both fully settled, no motion."),
]

MOUNTED_UNITS = {"h5_silver_knight", "h7_gryphon_rider"}


# ─── Weapon-hand canonical sides ─────────────────────────────────────────────
#
# v0.0.8.1 spec §0.2 rule 5: every unit's primary weapon must be held in
# THE SAME HAND across all 34 frames. Mismatches between frames are the
# leading cause of "the squire's sword teleports to the other hand mid-
# attack" complaints from playtest.
#
# Each entry says, for the canonical SE direction (front-right view):
#   weapon_hand   = "right" / "left" / "two-handed" / "none" (catapult)
#   weapon_visual = where the weapon should appear on the SCREEN in the SE
#                   shot — "screen_left" if held in the right hand of a
#                   front-facing character, "screen_right" if left hand,
#                   "centerline" if two-handed (catapult, longbow, captain's
#                   hammer at idle).
#
# For the NE (back-right) view the weapon visual is the MIRROR — held in
# the same hand of the character but appears on the opposite screen side
# because we're now looking at the back. The QA check uses these tables
# to flag wrong-hand frames automatically.
WEAPON_HAND_TABLE = {
    # unit_id : (weapon_hand, weapon_se_screen_side, off_hand_item)
    "h1_squire":           ("right",      "screen_left",   "empty"),
    "h2_longbow":           ("two-handed", "centerline",    "bow_held_with_two_hands"),
    "h3_field_priest":      ("right",      "screen_left",   "empty"),
    "h4_sorceress":         ("right",      "screen_left",   "empty"),
    "h5_silver_knight":     ("right",      "screen_left",   "shield_in_left"),
    "h6_catapult":          ("none",       "centerline",    "machine"),
    "h7_gryphon_rider":     ("right",      "screen_left",   "reins_in_left"),
    "h8_crusader_captain":  ("right",      "screen_left",   "empty"),
}


def weapon_hand_block(unit: str, direction: str) -> str:
    """Return a prompt fragment that fixes the weapon's hand and screen side
    for the given direction. Empty string for units with no weapon-hand
    constraint (catapult)."""
    info = WEAPON_HAND_TABLE.get(unit)
    if info is None:
        return ""
    hand, se_side, off_hand = info
    if hand == "none":
        # Mechanical units — no concept of weapon hand
        return ""
    # Compute the screen side for this direction. NE shows the BACK of the
    # character, so the weapon (still in the same physical hand) appears
    # on the opposite screen side from the SE shot.
    if direction == "se":
        screen_side = se_side
    elif direction == "ne":
        screen_side = "screen_right" if se_side == "screen_left" \
            else "screen_left" if se_side == "screen_right" \
            else "centerline"
    else:
        # Authored set is se/ne only; sw/nw are runtime mirrors.
        return ""

    if hand == "two-handed":
        return (
            f"WEAPON HAND (CRITICAL — must match every frame of this unit):\n"
            f"  Both hands hold the weapon. The weapon appears on the "
            f"{screen_side.replace('_', ' ')} of the canvas (centered on "
            f"the body's vertical midline)."
        )
    # right or left
    other_hand = "left" if hand == "right" else "right"
    off_text = ""
    if off_hand == "shield_in_left":
        off_text = ("The LEFT hand carries a shield (matches all other "
                    "frames; never swaps to the right hand).")
    elif off_hand == "reins_in_left":
        off_text = ("The LEFT hand holds the mount's reins.")
    elif off_hand == "empty":
        off_text = ("The LEFT hand is empty (no weapon, no shield, no "
                    "secondary item) for this unit.")
    elif off_hand == "bow_held_with_two_hands":
        off_text = ("Both hands grip the bow during combat poses.")
    return (
        f"WEAPON HAND (CRITICAL — must match every frame of this unit):\n"
        f"  The weapon is ALWAYS held in the character's {hand.upper()} hand. "
        f"The weapon must NEVER switch to the {other_hand} hand between "
        f"frames. From the {direction.upper()} view shown here, the weapon "
        f"is therefore visible on the {screen_side.replace('_', ' ')} side "
        f"of the canvas. {off_text}"
    )


# ─── FrameSpec ───────────────────────────────────────────────────────────────
@dataclass
class FrameSpec:
    unit: str
    action: str
    direction: str
    frame_idx: int

    @property
    def key(self) -> str:
        return f"{self.action}_{self.direction}_{self.frame_idx}"

    @property
    def filename(self) -> str:
        return f"{self.key}.png"


def build_unit_specs(unit: str) -> list[FrameSpec]:
    """FrameSpecs that the AI must generate. Excludes loop-copy frames."""
    out: list[FrameSpec] = []
    for action, ai_count in AI_FRAME_COUNTS.items():
        for direction in DIRS_AUTHORED:
            for i in range(ai_count):
                out.append(FrameSpec(unit=unit, action=action,
                                     direction=direction, frame_idx=i))
    return out


def get_pose_for(spec: FrameSpec) -> tuple[str, str]:
    """Return (pose_description, delta_from_prev_description)."""
    if spec.unit == "h6_catapult":
        return CATAPULT_POSES[spec.action][spec.frame_idx]
    if spec.action == "die" and spec.unit in MOUNTED_UNITS:
        return MOUNTED_DIE_POSES[spec.frame_idx]
    return ACTION_POSES[spec.action][spec.frame_idx]


def build_prompt(spec: FrameSpec) -> str:
    desc = UNITS.get(spec.unit, f"Unknown unit {spec.unit}")
    pose, delta = get_pose_for(spec)
    facing = DIR_PROMPT[spec.direction]
    total = AI_FRAME_COUNTS[spec.action]
    delta_block = (
        f"\n\nFRAME-TO-FRAME CONSISTENCY (compared to {spec.action}_"
        f"{spec.direction}_{spec.frame_idx - 1}):\n"
        f"  {delta}"
    ) if delta else ""
    weapon_block = weapon_hand_block(spec.unit, spec.direction)
    weapon_section = f"\n\n{weapon_block}" if weapon_block else ""

    return (
        f"{STYLE_PREAMBLE}\n\n"
        f"{BG_INSTRUCTION}\n\n"
        f"CHARACTER (must be IDENTICAL across all frames of this unit):\n"
        f"  {desc}"
        f"{weapon_section}\n\n"
        f"VIEW (must be IDENTICAL across all frames in this direction):\n"
        f"  {facing}\n\n"
        f"POSE for this frame ({spec.action} frame {spec.frame_idx}/{total - 1}):\n"
        f"  {pose}"
        f"{delta_block}\n\n"
        f"CONSTRAINTS:\n"
        f"  - The character's silhouette, height, color palette, helmet "
        f"shape, armor design, and weapon design MUST match other frames "
        f"of this unit EXACTLY.\n"
        f"  - The weapon stays in the SAME HAND throughout (see WEAPON "
        f"HAND block above) — it must not appear in the other hand in "
        f"any frame, even mid-swing.\n"
        f"  - The pose change from the previous frame should be SUBTLE — "
        f"at most one or two limbs visibly shift. This frame should "
        f"interpolate smoothly between the previous frame and the next.\n"
        f"  - Do NOT change the camera angle, lighting direction, or "
        f"background between frames.\n\n"
        f"OUTPUT:\n"
        f"  Single isolated character on a pure white background, no "
        f"other figures, no scenery, no border, no text overlays."
    )


# ─── Subprocess helpers ──────────────────────────────────────────────────────
def run_cmd(cmd: list[str], timeout: int = 360) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True,
                              timeout=timeout, check=False)
        return proc.returncode, proc.stdout, proc.stderr
    except subprocess.TimeoutExpired as exc:
        return 124, "", f"Timeout after {timeout}s: {exc}"


# ─── Stage A: Generate ──────────────────────────────────────────────────────
def stage_generate(unit: str, specs: list[FrameSpec], force: bool,
                   only_action: Optional[str], only_dir: Optional[str],
                   gen_model: str = "", gen_quality: str = "") -> dict:
    raw_dir = SEQ_ROOT / "human" / unit / "_raw"
    raw_dir.mkdir(parents=True, exist_ok=True)

    model = gen_model or GEN_MODEL
    quality = gen_quality or GEN_QUALITY
    if not quality and ("gpt-image-2" in model or "gpt-image-1.5" in model):
        quality = "medium"

    counts = {"total": 0, "skipped": 0, "ok": 0, "fail": 0}
    fails: list[dict] = []

    for spec in specs:
        if only_action and spec.action != only_action:
            continue
        if only_dir and spec.direction != only_dir:
            continue
        counts["total"] += 1
        raw_path = raw_dir / spec.filename
        if raw_path.exists() and not force:
            counts["skipped"] += 1
            continue

        prompt = build_prompt(spec)
        cli = [
            "animal-mediakit", "--json", "generate", "image",
            prompt,
            "--model", model,
            "-o", str(raw_path),
        ]
        if quality:
            cli += ["--quality", quality]
        timeout_s = 360 if "gpt-image" in model else 240
        code, out, err = run_cmd(cli, timeout=timeout_s)

        ok = (code == 0)
        if ok:
            try:
                data = json.loads(out.strip().splitlines()[-1])
                ok = (data.get("status") == "success" and raw_path.exists())
            except Exception:
                ok = False

        if ok:
            counts["ok"] += 1
            print(f"  GEN  {spec.key:24s} ok")
        else:
            counts["fail"] += 1
            msg = (err or out).strip()[:300]
            fails.append({"key": spec.key, "msg": msg})
            print(f"  GEN  {spec.key:24s} FAIL: {msg[:120]}")
        time.sleep(0.3)

    return {"unit": unit, "stage": "generate", "counts": counts,
            "fails": fails, "model": model, "quality": quality}


# ─── Stage B: Derive loop-closure frames ─────────────────────────────────────
def stage_derive(unit: str, specs: list[FrameSpec],
                 only_action: Optional[str], only_dir: Optional[str]) -> dict:
    """Mechanically copy walk_*_5 = walk_*_0 (and any other LOOP_COPY_RULES)."""
    raw_dir = SEQ_ROOT / "human" / unit / "_raw"
    counts = {"copied": 0, "missing_source": 0}

    for action, rules in LOOP_COPY_RULES.items():
        if only_action and only_action != action:
            continue
        for direction in DIRS_AUTHORED:
            if only_dir and only_dir != direction:
                continue
            for (dst_idx, src_idx) in rules:
                src_name = f"{action}_{direction}_{src_idx}.png"
                dst_name = f"{action}_{direction}_{dst_idx}.png"
                src_path = raw_dir / src_name
                dst_path = raw_dir / dst_name
                if not src_path.exists():
                    counts["missing_source"] += 1
                    print(f"  DERIVE {dst_name}: source {src_name} missing — "
                          f"skipping")
                    continue
                shutil.copyfile(src_path, dst_path)
                counts["copied"] += 1
                print(f"  DERIVE {dst_name} <- {src_name}")
    return {"unit": unit, "stage": "derive", "counts": counts}


# ─── Stage C: Process (white→alpha, trim, fit cell) ──────────────────────────
def stage_process(unit: str, only_action: Optional[str],
                  only_dir: Optional[str]) -> dict:
    """For each raw PNG (incl derived), produce a 128×128 cell PNG."""
    base = SEQ_ROOT / "human" / unit
    raw_dir = base / "_raw"
    cell_dir = base / "_raw_cell"
    cell_dir.mkdir(parents=True, exist_ok=True)

    # Build full atlas-frame list (incl loop-copy frames)
    full_specs: list[FrameSpec] = []
    for action, atlas_count in ATLAS_FRAME_COUNTS.items():
        for direction in DIRS_AUTHORED:
            for i in range(atlas_count):
                full_specs.append(FrameSpec(unit=unit, action=action,
                                            direction=direction, frame_idx=i))

    foot_norm = FOOT_NORM_OVERRIDE.get(unit, DEFAULT_FOOT_NORM)
    inner_w = CELL_SIZE - 2 * CELL_PADDING
    inner_h = CELL_SIZE - 2 * CELL_PADDING

    counts = {"ok": 0, "missing": 0, "fail": 0, "low_alpha": 0}

    for spec in full_specs:
        if only_action and spec.action != only_action:
            continue
        if only_dir and spec.direction != only_dir:
            continue
        raw_path = raw_dir / spec.filename
        if not raw_path.exists():
            counts["missing"] += 1
            continue

        intermediate = cell_dir / f"{spec.key}.intermediate.png"
        code, out, err = run_cmd([
            "magick", str(raw_path),
            "-fuzz", "8%",
            "-transparent", "white",
            "-trim", "+repage",
            "PNG32:" + str(intermediate),
        ], timeout=30)
        if code != 0 or not intermediate.exists():
            counts["fail"] += 1
            print(f"  PROC {spec.key:24s} magick FAIL {(err or out)[:100]}")
            continue

        try:
            with Image.open(intermediate).convert("RGBA") as im:
                w, h = im.size
                alpha = im.getchannel("A")
                bbox_pixels = w * h
                if bbox_pixels > 0:
                    hist = alpha.histogram()
                    nonzero = sum(hist[1:])
                    if nonzero / bbox_pixels < 0.10:
                        counts["low_alpha"] += 1
                        print(f"  PROC {spec.key:24s} LOW-ALPHA")

                scale = min(inner_w / w, inner_h / h)
                new_w = max(1, int(round(w * scale)))
                new_h = max(1, int(round(h * scale)))
                im_scaled = im.resize((new_w, new_h), Image.LANCZOS)

                cell_im = Image.new("RGBA", (CELL_SIZE, CELL_SIZE),
                                    (0, 0, 0, 0))
                paste_x = (CELL_SIZE - new_w) // 2
                foot_y = int(round(foot_norm[1] * CELL_SIZE))
                paste_y = foot_y - new_h
                paste_y = max(0, min(CELL_SIZE - new_h, paste_y))
                cell_im.paste(im_scaled, (paste_x, paste_y), im_scaled)

                cell_path = cell_dir / spec.filename
                cell_im.save(cell_path, "PNG")
                counts["ok"] += 1
        except Exception as exc:
            counts["fail"] += 1
            print(f"  PROC {spec.key:24s} pillow FAIL {exc}")
        finally:
            if intermediate.exists():
                intermediate.unlink()

    print(f"  Processed: ok={counts['ok']} missing={counts['missing']} "
          f"fail={counts['fail']} low_alpha={counts['low_alpha']}")
    return {"unit": unit, "stage": "process", "counts": counts}


# ─── Stage D: Pack (atlas.png + atlas.json) ──────────────────────────────────
def stage_pack(unit: str) -> dict:
    base = SEQ_ROOT / "human" / unit
    cell_dir = base / "_raw_cell"
    if not cell_dir.exists():
        return {"unit": unit, "stage": "pack",
                "error": f"no _raw_cell at {cell_dir}"}

    full_specs: list[FrameSpec] = []
    for action, atlas_count in ATLAS_FRAME_COUNTS.items():
        for direction in DIRS_AUTHORED:
            for i in range(atlas_count):
                full_specs.append(FrameSpec(unit=unit, action=action,
                                            direction=direction, frame_idx=i))

    atlas = Image.new("RGBA", (ATLAS_SIZE, ATLAS_SIZE), (0, 0, 0, 0))
    frames_meta: dict[str, dict] = {}
    placed = 0
    missing_keys: list[str] = []

    for idx, spec in enumerate(full_specs):
        gx = idx % GRID_W
        gy = idx // GRID_W
        x = gx * CELL_SIZE
        y = gy * CELL_SIZE
        cell_path = cell_dir / spec.filename
        if not cell_path.exists():
            missing_keys.append(spec.key)
            continue
        with Image.open(cell_path).convert("RGBA") as im:
            atlas.paste(im, (x, y), im)
        frames_meta[spec.key] = {"rect": [x, y, CELL_SIZE, CELL_SIZE]}
        placed += 1

    # Backstop: alias missing frames to action's frame 0
    for spec in full_specs:
        if spec.key in frames_meta:
            continue
        backstop = f"{spec.action}_{spec.direction}_0"
        if backstop in frames_meta:
            frames_meta[spec.key] = frames_meta[backstop]
        elif "idle_se_0" in frames_meta:
            frames_meta[spec.key] = frames_meta["idle_se_0"]

    if placed == 0:
        return {"unit": unit, "stage": "pack",
                "error": "no cells found; run process stage first"}

    atlas_png = base / "atlas.png"
    atlas.save(atlas_png, "PNG")

    # Build animations dict — mirrored sw/nw point at se/ne frame IDs
    animations = {}
    for action, count in ATLAS_FRAME_COUNTS.items():
        per_dir = {}
        for d in DIRS_ALL:
            src_dir = DIR_MIRROR.get(d, d)
            per_dir[d] = [f"{action}_{src_dir}_{i}" for i in range(count)]
        a_meta = {
            "loop": ACTION_LOOP[action],
            "fps": ACTION_FPS[action],
            "synthetic": False,
            "frames": per_dir,
        }
        if action == "attack":
            a_meta["hit_frame"] = ATTACK_HIT_FRAME
        animations[action] = a_meta

    # Add synthetic actions (hit)
    for sa, sa_def in SYNTHETIC_ACTIONS.items():
        animations[sa] = {
            "loop": sa_def["loop"],
            "fps": sa_def["fps"],
            "synthetic": True,
            "synthetic_kind": sa_def["synthetic_kind"],
            "duration": sa_def["duration"],
        }

    foot_norm = FOOT_NORM_OVERRIDE.get(unit, DEFAULT_FOOT_NORM)
    atlas_json = {
        "version": 2,
        "unit_id": unit,
        "race": "human",
        "atlas": {
            "image": "atlas.png",
            "size": [ATLAS_SIZE, ATLAS_SIZE],
            "cell": [CELL_SIZE, CELL_SIZE],
            "grid": [GRID_W, GRID_H],
            "padding": CELL_PADDING,
        },
        "anchor": {
            "foot_norm": list(foot_norm),
            "target_height": CELL_SIZE,
        },
        "fps_default": 10,
        "animations": animations,
        "frames": frames_meta,
    }
    atlas_json_path = base / "atlas.json"
    atlas_json_path.write_text(
        json.dumps(atlas_json, indent=2, ensure_ascii=False))

    # Bust Godot's import cache (see comments in v0.0.8 commit)
    import_path = atlas_png.with_suffix(".png.import")
    if import_path.exists():
        os.utime(import_path, None)
    godot_imported = REPO / ".godot/imported"
    if godot_imported.exists():
        wiped = 0
        for cache_file in godot_imported.glob("atlas.png-*"):
            try:
                cache_file.unlink()
                wiped += 1
            except OSError:
                pass
        if wiped > 0:
            print(f"    wiped {wiped} stale .godot/imported/atlas.png-* "
                  f"caches")

    print(f"  PACK {unit}: placed={placed} missing={len(missing_keys)}")
    if missing_keys:
        print(f"    missing keys (aliased to backstop): "
              f"{missing_keys[:10]}{'...' if len(missing_keys) > 10 else ''}")
    return {"unit": unit, "stage": "pack", "placed": placed,
            "missing": missing_keys}


# ─── Driver ──────────────────────────────────────────────────────────────────
def run_unit(unit: str, stages: list[str], force: bool,
             only_action: Optional[str], only_dir: Optional[str],
             gen_model: str = "", gen_quality: str = "") -> dict:
    print(f"\n=== {unit} ===")
    specs = build_unit_specs(unit)
    print(f"  AI frames in spec: {len(specs)} "
          f"(idle 2 + walk 5 + attack 6 + die 4) × 2 dirs = 34")
    if gen_model:
        print(f"  Generation model: {gen_model}"
              + (f"  --quality {gen_quality}" if gen_quality else ""))

    summary: dict = {"unit": unit, "stages": {}}

    if "generate" in stages:
        s = stage_generate(unit, specs, force, only_action, only_dir,
                           gen_model=gen_model, gen_quality=gen_quality)
        summary["stages"]["generate"] = s

    if "derive" in stages:
        s = stage_derive(unit, specs, only_action, only_dir)
        summary["stages"]["derive"] = s

    if "process" in stages:
        s = stage_process(unit, only_action, only_dir)
        summary["stages"]["process"] = s

    if "pack" in stages:
        s = stage_pack(unit)
        summary["stages"]["pack"] = s

    log_dir = SEQ_ROOT / "human" / unit / "_logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    (log_dir / "summary.json").write_text(
        json.dumps(summary, indent=2, ensure_ascii=False))
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--unit", help="Single unit_id (e.g. h1_squire)")
    parser.add_argument("--race", default="human",
                        help="Race for --all (default: human)")
    parser.add_argument("--all", action="store_true",
                        help="Process all units in the race")
    parser.add_argument("--stages", default="generate,derive,process,pack",
                        help="Comma-separated subset of stages to run")
    parser.add_argument("--force", action="store_true",
                        help="Force regenerate even if raw exists")
    parser.add_argument("--only-action",
                        choices=["idle", "walk", "attack", "die"],
                        help="Restrict to one action")
    parser.add_argument("--only-dir", choices=DIRS_AUTHORED,
                        help="Restrict to one direction (se/ne authored only)")
    parser.add_argument("--gen-model", default="",
                        help=f"Override gen model (default: {GEN_MODEL})")
    parser.add_argument("--gen-quality", default="",
                        help=f"Quality flag (default: {GEN_QUALITY})")
    args = parser.parse_args()

    stages = [s.strip() for s in args.stages.split(",") if s.strip()]
    valid = {"generate", "derive", "process", "pack"}
    bad = [s for s in stages if s not in valid]
    if bad:
        sys.stderr.write(f"Unknown stage(s): {bad}\n")
        sys.exit(2)

    if args.unit:
        units = [args.unit]
    elif args.all:
        if args.race != "human":
            sys.stderr.write(f"Only --race human supported for now\n")
            sys.exit(2)
        units = list(UNITS.keys())
    else:
        sys.stderr.write("Specify --unit or --all\n")
        sys.exit(2)

    grand: dict = {"units": {}}
    for u in units:
        if u not in UNITS:
            print(f"WARNING: unit {u} not in UNITS dict; skipping")
            continue
        grand["units"][u] = run_unit(
            u, stages, args.force, args.only_action, args.only_dir,
            gen_model=args.gen_model, gen_quality=args.gen_quality,
        )

    summary_path = SEQ_ROOT / "_logs"
    summary_path.mkdir(parents=True, exist_ok=True)
    out_path = summary_path / f"run_{int(time.time())}.json"
    out_path.write_text(json.dumps(grand, indent=2, ensure_ascii=False))
    print(f"\nGrand summary: {out_path}")


if __name__ == "__main__":
    main()
