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
ART_ROOT = REPO_ROOT / "art/units_skeletal/human"

# Default model. Phase 3 H1 was generated with Gemini 3.1 flash-image-preview.
GEMINI_MODEL = "gemini/gemini-3.1-flash-image-preview"

# How many times to retry if atlas_infer doesn't find 12 components.
MAX_ATTEMPTS = 3


@dataclass
class UnitDef:
    unit_id: str
    description: str   # Goes into the §4.1 prompt {CHARACTER_DESCRIPTION_FOR_THIS_UNIT} slot.
    weapon_hint: str   # English weapon noun-phrase used in the disassembly clause.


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
}


# --- Pipeline -----------------------------------------------------------

def render_prompt(unit: UnitDef) -> str:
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

    best: Optional[Tuple[int, int, Path, Path, Path, Path]] = None  # (score, attempt, png, json, rgba, overlay)

    for attempt in range(1, max_attempts + 1):
        print(f"\n[{unit_id}] attempt {attempt}/{max_attempts}")
        atlas_png = log_dir / f"attempt{attempt}_atlas.png"
        atlas_json = log_dir / f"attempt{attempt}_atlas.json"
        atlas_rgba = log_dir / f"attempt{attempt}_atlas_rgba.png"
        atlas_overlay = log_dir / f"attempt{attempt}_atlas_overlay.png"

        if not run_mediakit(prompt, atlas_png):
            print(f"  [{unit_id}] mediakit failed, retrying")
            continue

        n_components, n_bones = run_atlas_infer(
            atlas_png, atlas_json, atlas_rgba, atlas_overlay,
        )

        # Score: bones_written has highest weight (since 12 bones means
        # all bones got matched), then component count proximity to 12.
        # Prefer >= 12 components (allows extras to be ignored) over <12.
        if n_components < 0:
            score = -1000
        else:
            score = n_bones * 100
            # Penalty for being far from 12 components (above 12 = small penalty,
            # below 12 = larger penalty since we'll be missing bones)
            if n_components < 12:
                score -= (12 - n_components) * 20
            else:
                score -= (n_components - 12) * 5

        print(f"  [{unit_id}] attempt {attempt} score={score}")

        if best is None or score > best[0]:
            best = (
                score,
                attempt,
                atlas_png,
                atlas_json,
                atlas_rgba,
                atlas_overlay,
            )

        if n_bones == 12:
            print(f"  [{unit_id}] perfect (12/12 bones), stopping early")
            break

    if best is None:
        print(f"[{unit_id}] all attempts failed")
        return False

    score, attempt, png, jsn, rgba, overlay = best
    print(
        f"\n[{unit_id}] selecting attempt {attempt} (score={score}). "
        "Copying to canonical filenames."
    )
    shutil.copy2(png, final_atlas)
    shutil.copy2(jsn, final_json)
    if rgba.exists():
        shutil.copy2(rgba, final_rgba)
    if overlay.exists():
        shutil.copy2(overlay, final_overlay)

    # Quick sanity print of the produced atlas.json bone count.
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
