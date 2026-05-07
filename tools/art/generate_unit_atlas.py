#!/usr/bin/env python3
"""
v0.0.7 — Batch atlas generator for human race units.

Drives the units-art-spec.md §4 atlas pipeline for any human-rig unit:

  1. Compose the §4.1 atlas prompt template + the unit-specific
     {CHARACTER_DESCRIPTION_FOR_THIS_UNIT} blurb (registered below).
  2. Call `animal-mediakit generate image` with Gemini 3.1 flash-image
     to render a 1024x1024 atlas.png (white bg, 12 separated parts).
  3. Run `tools/art/atlas_infer.py` on it, requesting an RGBA copy +
     debug overlay. atlas_infer reports the number of detected
     components on stdout — we parse it.
  4. If the component count != 12, retry up to MAX_ATTEMPTS times
     (default 3), keeping the best attempt (closest to 12 from above).
  5. Drop the final atlas.png / atlas_rgba.png / atlas.json /
     atlas_overlay.png under
       art/units_skeletal/human/{unit_id}/

Usage:
    # Generate all units:
    python3 tools/art/generate_unit_atlas.py --all

    # Generate a single unit:
    python3 tools/art/generate_unit_atlas.py h2_longbow

    # Force regenerate (ignore existing atlas.json):
    python3 tools/art/generate_unit_atlas.py h5_silver_knight --force

This script keeps a per-attempt log under
  art/units_skeletal/human/{unit_id}/_logs/
so you can inspect why earlier attempts were rejected without
re-running Gemini.

Why a custom driver and not raw CLI per unit?
- atlas generation is non-deterministic; the deciding criterion is
  "atlas_infer.py finds exactly 12 separated components". Without a
  retry loop we'd have to baby-sit each unit by hand.
- 5 units × ~3 attempts × 30-90 sec/attempt = ~25 min unattended,
  much better than 5x manual sessions.
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
ATLAS_INFER = REPO_ROOT / "tools/art/atlas_infer.py"
ATLAS_GRID = REPO_ROOT / "tools/art/atlas_grid.py"
ART_ROOT = REPO_ROOT / "art/units_skeletal/human"
RIG_DIR = REPO_ROOT / "data/rigs"

# Default model. Phase 3 H1 was generated with Gemini 3.1 flash-image-preview.
GEMINI_MODEL = "gemini/gemini-3.1-flash-image-preview"

# How many times to retry if atlas_infer doesn't find the expected number
# of bones.
MAX_ATTEMPTS = 3


@dataclass
class UnitDef:
    """Humanoid (12-bone) unit. Uses atlas_infer.py + free-form
    disassembly prompt template. Subclass `GridUnitDef` instead for
    non-humanoid rigs that need a fixed grid layout."""
    unit_id: str
    description: str   # Goes into the §4.1 prompt {CHARACTER_DESCRIPTION_FOR_THIS_UNIT} slot.
    weapon_hint: str   # English weapon noun-phrase used in the disassembly clause.
    pipeline: str = "humanoid"


@dataclass
class GridUnitDef:
    """Non-humanoid unit (catapult, gryphon, golem, ...). Uses
    atlas_grid.py: prompt instructs Gemini to draw exactly one part
    per fixed grid cell, then we flood-fill INSIDE each cell to
    extract bboxes. Way more reliable than free-form spatial
    classification when the body plan has no shared anatomy
    convention.
    """
    unit_id: str
    rig_id: str         # Resolves to data/rigs/<rig_id>.json.
    grid: Tuple[int, int]   # (ncols, nrows). Must equal len(cell_layout).
    cell_layout: List[Tuple[str, str]]   # Row-major list of
                                          # (bone_name, prompt_blurb).
                                          # Use bone="_skip" + blurb="" to
                                          # leave a cell empty.
    expected_bones: int        # Count of non-skip bones (used for retry-loop scoring).
    style: str = (
        "clean cartoon vector art, 2-3px black outlines, flat colours, "
        "soft upper-left lighting, restricted 16-colour palette"
    )
    pipeline: str = "grid"


# The §4.1 generic prompt template, copied verbatim from
# docs/03-units-races/units-art-spec.md and tweaked into f-string slots.
PROMPT_TEMPLATE = """An EXPLODED PARTS DIAGRAM (model-kit style disassembly sheet) for a
2D top-down RTS game character. Single image 1024x1024 pixels, pure
white background (#FFFFFF, no gradient, no shadow, no ground).

THIS IS NOT A FULL CHARACTER ILLUSTRATION. Do NOT draw the full
assembled character standing in a pose. Draw EXACTLY 12 SEPARATE
disconnected body-part pieces floating on the white background, as
if a model kit were laid out flat for inspection. Think of an
anatomy chart or a paper-doll cutout sheet, NOT a hero portrait.

ABSOLUTELY NO TEXT, NO LABELS, NO NUMBERS, NO ANNOTATIONS, NO
ARROWS, NO FRAMES anywhere on the image. The image must contain
ONLY artwork pixels of the 12 floating parts.

Layout (4 rows of separated parts, gap >= 24 pixels of pure white
between any two pieces, NEVER touching):

  Row 1 (top):    [head with helmet/hood, alone, centred]
  Row 2 (upper):  [right upper arm] [chest piece, alone] [left upper arm]
  Row 3 (mid):    [right forearm+hand] [waist sash piece, ALONE] [left forearm+hand]
  Row 4 (lower):  [right thigh] [right shin+boot] [left thigh] [left shin+boot]
  Right side:     [the weapon, vertical, floating off to the side]

The 12 parts, in detail:
  1.  head (with helmet, hood or hat — head + headwear count as ONE part)
  2.  chest piece — JUST the upper torso / breastplate / chest armour.
      MUST NOT include shoulders attached, MUST NOT include the waist
      sash, MUST NOT include arms attached. End the chest cleanly at
      the shoulders and at the waistline.
  3.  waist sash / belt piece — a SHORT HORIZONTAL STRIP showing only
      the belt + waist sash, drawn entirely SEPARATE from the chest.
      MUST NOT have legs hanging from it.
  4.  right upper arm: ONLY the shoulder + biceps section. Stops at the
      elbow. NO forearm, NO hand, NO gauntlet attached. This piece must
      look like a separate stubby segment.
  5.  left upper arm  (mirror of right; same separation rule)
  6.  right forearm + gloved hand: ONLY the segment from elbow to
      fingertips. Drawn as a SEPARATE floating piece with at least 24
      px of pure white space at its top edge so it does NOT touch the
      upper arm above it. The forearm and upper arm must be clearly
      severed at the elbow.
  7.  left forearm + gloved hand (mirror; same separation rule)
  8.  right thigh: ONLY the hip-to-knee segment of the leg. NO knee
      armour, NO shin, NO boot attached. Stop the piece cleanly above
      the knee.
  9.  left thigh
  10. right shin + boot: ONLY the segment from knee to toe, drawn as a
      SEPARATE floating piece with 24+ px of pure white above it so it
      does NOT touch the thigh. Knee armour belongs to this piece.
  11. left shin + boot (same separation rule)
  12. weapon ({WEAPON_HINT}) — drawn vertically off to one side,
      floating, NOT held by any hand.

CRITICAL: do not draw the character standing as one piece. Each of
the 12 items above MUST be a separate floating shape with at least
24 pixels of pure white space surrounding it. A floodfill extractor
counts connected pixel regions — if any two parts touch, they merge
into one region and the asset is unusable.

EXTRA-CRITICAL FOR ARMOURED CHARACTERS: when the unit wears a full
plate suit, the most common failure mode is drawing the limbs as
single uninterrupted columns (full arm = upper arm + forearm fused;
full leg = thigh + shin fused). DO NOT do this. Each limb MUST be
drawn as TWO disconnected pieces with a clear pure-white gap at the
elbow (for arms) and at the knee (for legs). The end goal is 12
SEPARATE shapes, regardless of armour style.

Style: clean cartoon vector art, 2-3px black outlines, flat colours,
soft upper-left lighting, restricted 16-colour palette, semi-pixel
chibi proportion (3 head-high body when mentally assembled).

Character: {CHARACTER_DESCRIPTION_FOR_THIS_UNIT}

Reminder: the output is ONLY the 12 disassembled parts on white. No
hero pose, no scene, no text, no labels."""


# --- Per-unit descriptions, sourced from
#     docs/03-units-races/units-art-spec.md §1.
#     Each blurb describes the character + weapon. Weapon goes in two
#     places (description for color/style + WEAPON_HINT for the
#     disassembly clause) so Gemini gets a strong cross-reference.

UNITS: Dict[str, UnitDef] = {
    "h2_longbow": UnitDef(
        unit_id="h2_longbow",
        description=(
            "lean human longbow archer of the Iron Pact: lowered green "
            "forest hood revealing dark hair, sage green hood (#4A6B3A), "
            "brown leather scale armor (#8B5A3C) over a royal blue "
            "(#4A90E2) inner tunic, brown leather bracers, dark green "
            "trousers, brown leather boots. Focused face, left eye "
            "slightly squinted from aiming. The weapon is a tall "
            "two-handed wooden longbow with a light beige bowstring "
            "and a brown leather grip wrap; draw the bow as a single "
            "vertical wooden stave with simple curved tips."
        ),
        weapon_hint="a vertical wooden longbow",
    ),

    "h3_field_priest": UnitDef(
        unit_id="h3_field_priest",
        description=(
            "young female field priest / nun of the Iron Pact: white "
            "ivory robe (#F5F5DC) with thin gold trim (#E8B453), "
            "white hooded headscarf framing a calm gentle face, golden "
            "cross pendant on the chest plate, long sleeves, white "
            "robe hem, simple sandals. Skin warm pale (#FFE4C4). The "
            "weapon is a wooden staff: a simple light-brown wooden "
            "shaft topped with a small gold ring holding a glowing "
            "warm-yellow crystal (#F5C842); the crystal sits at the "
            "very top of the staff like a lantern."
        ),
        weapon_hint="a wooden priest staff with a yellow crystal at the top",
    ),

    "h4_sorceress": UnitDef(
        unit_id="h4_sorceress",
        description=(
            "young female sorceress of the Iron Pact royal academy: "
            "long flowing midnight blue (#1E3A5F) robe with silver "
            "(#C0C0C0) cord trim down the front, no hood (long pale "
            "blue hair flowing free, the head shows the hair as part "
            "of the head silhouette), silver bracers, dark blue boots. "
            "Cool elegant face, faint silver star tattoo on the left "
            "cheek. Skin pale (#FFE4B5). The weapon is a tall slim "
            "magical staff: dark blue wooden shaft with silver "
            "filigree, crowned with a hexagonal moonlight blue crystal "
            "(#87CEEB) glowing softly."
        ),
        weapon_hint="a tall magical staff with a blue hexagonal crystal at the top",
    ),

    "h5_silver_knight": UnitDef(
        unit_id="h5_silver_knight",
        description=(
            "elite Silver Knight of the Iron Pact, slightly taller "
            "than a regular footsoldier: full bright silver "
            "(#E5E5E5) plate armor head-to-toe, closed great helm "
            "with a thin T-shaped visor slit (NO face visible) and a "
            "small ruby red (#DC143C) crest jewel on the forehead, "
            "armoured shoulder pauldrons, gauntleted hands, plate "
            "greaves, plate boots. A short royal blue (#4A90E2) "
            "tabard hangs from the waist as the pelvis sash. The "
            "weapon is a long two-handed knight's longsword with a "
            "silver crossguard and a royal-blue leather wrapped grip; "
            "the blade is straight, polished bright silver."
        ),
        weapon_hint="a long two-handed silver knight's sword",
    ),

    "h8_crusader_captain": UnitDef(
        unit_id="h8_crusader_captain",
        description=(
            "Crusader Captain of the Iron Pact, the kingdom's highest "
            "production-line officer with a near-hero feel: 3.5-head "
            "tall, ivory white (#FFFAF0) plate armor with warm gold "
            "(#F5C842) trim and embossed sun motifs on the breastplate "
            "and pauldrons, an open visor great helm revealing a "
            "stern bearded older face with a short brown beard, "
            "white-and-gold gauntlets, white plate greaves and boots. "
            "A crimson (#B22222) waist sash serves as the pelvis "
            "strip. The weapon is a long two-handed greatsword with a "
            "gold cross-guard, white wrapped grip, and a polished "
            "silver blade engraved with a small kingdom cross near "
            "the hilt."
        ),
        weapon_hint="a long two-handed greatsword with a gold cross-guard",
    ),

    # ── Non-humanoid grid-pipeline units ────────────────────────────────
    # H6 catapult: 5 bones laid out in a 3x2 grid.
    #   Row 1: base_chassis (large)   | wheels       | weight_box
    #   Row 2: arm_throw              | banner       | (empty)
    "h6_catapult": GridUnitDef(
        unit_id="h6_catapult",
        rig_id="h6_catapult",
        grid=(3, 2),
        expected_bones=5,
        cell_layout=[
            ("base_chassis",
             "the WOODEN FRAME / chassis of an Iron Pact siege catapult: "
             "a low rectangular timber frame (deep brown wood #8B5A3C) "
             "with diagonal cross-braces, dark iron reinforcement bands "
             "(#4A4A4A), no wheels, no throwing arm, no counterweight, "
             "no banner — JUST the frame itself, drawn in profile so "
             "both side panels are visible."),
            ("wheels",
             "TWO matching wooden cart-wheels drawn side-by-side as one "
             "horizontal piece: dark wood spokes, iron rim, axle peg "
             "between them. NO chassis, NO frame, NO ground."),
            ("weight_box",
             "a small SQUARE COUNTERWEIGHT box: heavy stone-filled "
             "wooden crate with iron banding and a hinge ring on top "
             "(it'll be hung from the chassis arm by the hinge ring). "
             "Just the crate, no chains, no rope."),
            ("arm_throw",
             "a long wooden THROWING ARM with a basket / sling on top: "
             "tall vertical wooden beam (dark brown), the upper end has "
             "a small woven sling pouch holding a stone, the lower end "
             "has a hinge ring for mounting. NO chassis, NO ropes."),
            ("banner",
             "a tall wooden FLAG POLE with a royal-blue (#4A90E2) "
             "rectangular banner showing a small white kingdom cross. "
             "Pole runs vertically; banner hangs from the top half. "
             "JUST the pole + banner, no mounting hardware."),
            ("_skip", ""),
        ],
        style=(
            "clean cartoon vector art, 2-3px black outlines, flat "
            "wood-and-iron palette, soft upper-left lighting, no "
            "shading gradients other than a single 1-tone shadow per "
            "surface, semi-pixel chibi proportions"
        ),
    ),

    # H7 gryphon rider: 7 bones laid out in a 3x3 grid (with 2 empty).
    #   Row 1: mount_body (large)     | wing_left    | wing_right
    #   Row 2: rider_torso            | rider_arm    | rider_leg
    #   Row 3: weapon_hammer          | (empty)      | (empty)
    "h7_gryphon_rider": GridUnitDef(
        unit_id="h7_gryphon_rider",
        rig_id="h7_gryphon_rider",
        grid=(3, 3),
        expected_bones=7,
        cell_layout=[
            ("mount_body",
             "the BODY of a gryphon (lion + eagle hybrid) WITHOUT wings, "
             "WITHOUT rider: golden-brown lion rear quarters + creamy "
             "white feathered eagle front quarters and head with a "
             "fierce beak and golden eye. Side-profile, no wings, no "
             "saddle, no human."),
            ("wing_left",
             "a single LEFT wing of the gryphon, viewed in profile: "
             "wide spread feathered wing, white #F8F8FF feathers with "
             "darker grey wingtip, NO body attached. The wing should "
             "look like it could be glued onto a body — show the "
             "shoulder root cleanly."),
            ("wing_right",
             "a single RIGHT wing of the gryphon (mirror of wing_left): "
             "white feathers, grey tip, shoulder root visible, no body."),
            ("rider_torso",
             "an Iron Pact KNIGHT TORSO + HEAD ONLY (no arms, no legs): "
             "polished steel breastplate (#C0C0C0) over chainmail, "
             "royal-blue (#4A90E2) short cape attached at the shoulders, "
             "pot helm with cheek guards revealing a stern face, no "
             "weapon, NO arms attached, NO legs attached."),
            ("rider_arm",
             "a single human KNIGHT ARM holding nothing: full plate "
             "pauldron + bracer + gauntleted fist, royal-blue cloth "
             "wrap at the elbow. Arm shown straight, hand open ready "
             "to grip a weapon. NO body, NO weapon."),
            ("rider_leg",
             "a single armoured KNIGHT LEG straddling something (knee "
             "slightly bent inward as if gripping a saddle): plate "
             "greaves over chainmail, leather riding boot. JUST the "
             "leg, no body, no saddle."),
            ("weapon_hammer",
             "a heavy two-handed WAR HAMMER: long wooden haft with "
             "leather grip wrap, large iron hammer head with a flat "
             "striking face and a small spike on the back. Vertical "
             "orientation, head at the top."),
            ("_skip", ""),
            ("_skip", ""),
        ],
        style=(
            "clean cartoon vector art, 2-3px black outlines, flat "
            "colours, soft upper-left lighting, restricted 16-colour "
            "palette, semi-pixel chibi proportions"
        ),
    ),
}


# --- Grid prompt template (non-humanoid rigs) ----------------------------
#
# Used by atlas_grid.py-driven units. Forces a strict grid layout so
# we can flood-fill bbox-per-cell without spatial heuristics.

GRID_PROMPT_TEMPLATE = """A grid-layout PARTS DIAGRAM for a 2D top-down
RTS game asset. Single image 1024x1024 pixels, pure white background
(#FFFFFF, no gradient, no shadow, no ground).

This is NOT a hero illustration. The image is split into an EXACT
{GRID_NCOLS}-column by {GRID_NROWS}-row grid (cell size
{CELL_W}x{CELL_H} pixels). Every cell shows ONE clearly separated
piece of the asset, drawn floating on a pure white cell background
with a 24-pixel gutter of pure white between cells. NO part may
cross a cell boundary; every part fits well inside its cell.

ABSOLUTELY NO TEXT, NO LABELS, NO NUMBERS, NO ANNOTATIONS, NO
ARROWS, NO GRID LINES anywhere on the image. The image must contain
ONLY the artwork pixels of each part on white.

Cell layout (read top-left to bottom-right, row by row):
{CELL_LIST}

Style: {STYLE}.

Theme / colour palette: {THEME}.

Critical: each part must have at least 24 pixels of pure white
space surrounding it. A flood-fill bounding-box extractor scans
each cell independently — if a part bleeds into the gutter, the
adjacent cell's part will be merged with it and the asset is
unusable. Avoid drawing the assembled asset as one piece; THIS IS
A DISASSEMBLY DIAGRAM."""


# --- Pipeline -----------------------------------------------------------

def render_prompt(unit) -> str:
    if isinstance(unit, GridUnitDef):
        ncols, nrows = unit.grid
        cell_w = 1024 // ncols
        cell_h = 1024 // nrows
        cell_lines = []
        for i, (bone, blurb) in enumerate(unit.cell_layout):
            row = i // ncols
            col = i % ncols
            label = f"  Row {row + 1}, col {col + 1}"
            if bone == "_skip" or not blurb:
                cell_lines.append(f"{label}: empty cell (leave pure white)")
            else:
                cell_lines.append(f"{label}: {blurb}")
        # The grid template needs THEME interpolated; for non-humanoids
        # we treat description-equivalent metadata via separate fields
        # — see h6/h7 entries.
        # We compose THEME from the unit's `style` + a "theme" fallback
        # from cell content; simplest approach: ask the user to embed
        # the theme directly in the first cell blurb. Here we just use
        # `unit.style` for both style and theme prefix.
        theme = "see per-cell blurbs for character-specific colour cues"
        return (
            GRID_PROMPT_TEMPLATE
            .replace("{GRID_NCOLS}", str(ncols))
            .replace("{GRID_NROWS}", str(nrows))
            .replace("{CELL_W}", str(cell_w))
            .replace("{CELL_H}", str(cell_h))
            .replace("{CELL_LIST}", "\n".join(cell_lines))
            .replace("{STYLE}", unit.style)
            .replace("{THEME}", theme)
        )
    return (
        PROMPT_TEMPLATE
        .replace("{WEAPON_HINT}", unit.weapon_hint)
        .replace("{CHARACTER_DESCRIPTION_FOR_THIS_UNIT}", unit.description)
    )


def run_mediakit(prompt: str, out_path: Path) -> bool:
    """Call animal-mediakit. Returns True on success."""
    cmd = [
        "animal-mediakit", "generate", "image", prompt,
        "--model", GEMINI_MODEL,
        "-o", str(out_path),
    ]
    print(f"  [mediakit] generating → {out_path.name}")
    try:
        result = subprocess.run(
            cmd, capture_output=True, text=True, timeout=180,
        )
    except subprocess.TimeoutExpired:
        print("  [mediakit] TIMEOUT (>180s)")
        return False
    if result.returncode != 0:
        print(f"  [mediakit] failed (rc={result.returncode})")
        # Last 10 lines for diagnostics:
        for ln in (result.stderr or "").splitlines()[-10:]:
            print(f"      {ln}")
        return False
    return out_path.exists() and out_path.stat().st_size > 1024


def run_atlas_infer(
    atlas_png: Path,
    out_json: Path,
    rgba_out: Path,
    overlay_out: Path,
) -> Tuple[int, int]:
    """Run atlas_infer; return (n_components, n_bones_written).

    atlas_infer prints
        '[atlas_infer] found N components'
        '[atlas_infer] wrote ... (M/12 bones)'
    so we parse those.
    """
    cmd = [
        sys.executable, str(ATLAS_INFER),
        str(atlas_png), str(out_json),
        "--rgba-out", str(rgba_out),
        "--debug-overlay", str(overlay_out),
    ]
    print(f"  [atlas_infer] {atlas_png.name} → {out_json.name}")
    result = subprocess.run(cmd, capture_output=True, text=True)
    out = result.stdout + "\n" + result.stderr

    n_components = -1
    n_bones = 0
    m_components = re.search(r"found (\d+) components", out)
    if m_components:
        n_components = int(m_components.group(1))
    m_bones = re.search(r"\((\d+)/(\d+) bones\)", out)
    if m_bones:
        n_bones = int(m_bones.group(1))
    print(
        f"  [atlas_infer] components={n_components} bones_written={n_bones}"
    )
    return n_components, n_bones


def run_atlas_grid(
    atlas_png: Path,
    out_json: Path,
    rgba_out: Path,
    overlay_out: Path,
    rig_path: Path,
    bone_order: List[str],
    grid: Tuple[int, int],
) -> int:
    """Run atlas_grid.py; return n_bones_written (parsed from stdout).

    Unlike atlas_infer, the cell count is fixed, so n_bones_written
    == len(bone_order) for a perfect run; anything less means a cell
    contained no detectable component (Gemini left it blank or merged
    two parts in one cell).
    """
    cmd = [
        sys.executable, str(ATLAS_GRID),
        "--image", str(atlas_png),
        "--rig", str(rig_path),
        "--bone-order", ",".join(bone_order),
        "--grid", f"{grid[0]}x{grid[1]}",
        "--out-json", str(out_json),
        "--rgba-out", str(rgba_out),
        "--debug-overlay", str(overlay_out),
    ]
    print(f"  [atlas_grid] {atlas_png.name} → {out_json.name}")
    result = subprocess.run(cmd, capture_output=True, text=True)
    out = result.stdout + "\n" + result.stderr
    n_bones = 0
    m = re.search(r"\((\d+)/(\d+) bones\)", out)
    if m:
        n_bones = int(m.group(1))
    print(f"  [atlas_grid] bones_written={n_bones}")
    if result.returncode not in (0, 2):
        for ln in out.splitlines()[-15:]:
            print(f"      {ln}")
    return n_bones


def generate_unit(
    unit_id: str,
    force: bool = False,
    max_attempts: int = MAX_ATTEMPTS,
) -> bool:
    if unit_id not in UNITS:
        print(f"ERROR: unknown unit '{unit_id}'. Known: {list(UNITS)}")
        return False
    unit = UNITS[unit_id]
    out_dir = ART_ROOT / unit_id
    out_dir.mkdir(parents=True, exist_ok=True)
    log_dir = out_dir / "_logs"
    log_dir.mkdir(parents=True, exist_ok=True)

    final_atlas = out_dir / "atlas.png"
    final_json = out_dir / "atlas.json"
    final_rgba = out_dir / "atlas_rgba.png"
    final_overlay = out_dir / "atlas_overlay.png"

    if final_json.exists() and not force:
        print(f"[{unit_id}] atlas.json already exists, skipping (use --force)")
        return True

    prompt = render_prompt(unit)
    (log_dir / "prompt.txt").write_text(prompt)

    is_grid = isinstance(unit, GridUnitDef)
    expected = (unit.expected_bones if is_grid else 12)

    best: Optional[Tuple[int, int, Path, Path, Path, Path]] = None

    for attempt in range(1, max_attempts + 1):
        print(f"\n[{unit_id}] attempt {attempt}/{max_attempts}")
        atlas_png = log_dir / f"attempt{attempt}_atlas.png"
        atlas_json = log_dir / f"attempt{attempt}_atlas.json"
        atlas_rgba = log_dir / f"attempt{attempt}_atlas_rgba.png"
        atlas_overlay = log_dir / f"attempt{attempt}_atlas_overlay.png"

        if not run_mediakit(prompt, atlas_png):
            print(f"  [{unit_id}] mediakit failed, retrying")
            continue

        if is_grid:
            bone_order = [b for b, _ in unit.cell_layout]
            rig_path = RIG_DIR / f"{unit.rig_id}.json"
            n_bones = run_atlas_grid(
                atlas_png, atlas_json, atlas_rgba, atlas_overlay,
                rig_path, bone_order, unit.grid,
            )
            score = n_bones * 100
        else:
            n_components, n_bones = run_atlas_infer(
                atlas_png, atlas_json, atlas_rgba, atlas_overlay,
            )
            if n_components < 0:
                score = -1000
            else:
                score = n_bones * 100
                if n_components < 12:
                    score -= (12 - n_components) * 20
                else:
                    score -= (n_components - 12) * 5

        print(f"  [{unit_id}] attempt {attempt} score={score} "
              f"(bones {n_bones}/{expected})")

        if best is None or score > best[0]:
            best = (
                score,
                attempt,
                atlas_png,
                atlas_json,
                atlas_rgba,
                atlas_overlay,
            )

        if n_bones >= expected:
            print(f"  [{unit_id}] perfect ({expected}/{expected} bones), "
                  "stopping early")
            break

    if best is None:
        print(f"[{unit_id}] all attempts failed")
        return False

    score, attempt, png, jsn, rgba, overlay = best
    print(
        f"\n[{unit_id}] selecting attempt {attempt} (score={score}). "
        "Copying to canonical filenames."
    )
    if not png.exists():
        print(f"[{unit_id}] best attempt's PNG missing — failure")
        return False
    if not jsn.exists():
        # atlas_grid / atlas_infer crashed before writing json; we
        # can still keep the PNG for diagnosis but the asset isn't
        # usable. Don't overwrite the canonical files.
        print(f"[{unit_id}] best attempt's atlas.json missing — failure")
        return False
    shutil.copy2(png, final_atlas)
    shutil.copy2(jsn, final_json)
    if rgba.exists():
        shutil.copy2(rgba, final_rgba)
    if overlay.exists():
        shutil.copy2(overlay, final_overlay)

    try:
        meta = json.loads(final_json.read_text())
        print(
            f"[{unit_id}] atlas.json has {len(meta.get('parts', {}))} bones"
        )
    except Exception as e:
        print(f"[{unit_id}] atlas.json unreadable: {e}")
        return False

    return True


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("unit", nargs="?", help="unit_id (e.g. h2_longbow). Required if --all not used.")
    ap.add_argument("--all", action="store_true",
                    help="Generate all units defined in this script.")
    ap.add_argument("--force", action="store_true",
                    help="Regenerate even if atlas.json exists.")
    ap.add_argument("--max-attempts", type=int, default=MAX_ATTEMPTS)
    args = ap.parse_args()

    targets: List[str]
    if args.all:
        targets = list(UNITS.keys())
    elif args.unit:
        targets = [args.unit]
    else:
        ap.print_help()
        return 1

    failures: List[str] = []
    for uid in targets:
        ok = generate_unit(uid, force=args.force, max_attempts=args.max_attempts)
        if not ok:
            failures.append(uid)

    print(
        "\n========================================\n"
        f"SUMMARY: {len(targets) - len(failures)}/{len(targets)} succeeded"
    )
    if failures:
        print("Failed units:", failures)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
