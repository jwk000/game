#!/usr/bin/env python3
"""v0.0.8 — Audit AI-generated frames for direction errors using Vision QA.

Why not eyeball it? With 8 units × ~34 frames each = ~270 images, manual
review is slow and biased. Gemini's vision model is fast (~2s/img) and
catches the systematic errors we keep seeing:

  - SE frames that are drawn facing front-left (mirrored)
  - NE frames where the model "forgot to draw a back" and painted a face
  - attack/death frames that broke the body twist mid-action

Pipeline:
  1. For each authored frame in art/units_seq/{race}/{unit}/_raw/, ask the
     Vision model: "is this character facing FRONT-RIGHT (or BACK-RIGHT)?"
     using a strict JSON-output prompt.
  2. Aggregate verdicts per (action, direction, frame_idx).
  3. Print the BAD frames as a list of `--only-action X --only-dir Y`
     style invocations you can copy-paste back to gen_unit_sequence_atlas.py
     OR pass --auto-regen to call the generator directly.

Usage:
    tools/art/check_directions.py --unit h1_squire
    tools/art/check_directions.py --unit h1_squire --auto-regen

The verdict JSON is cached at art/units_seq/{race}/{unit}/_logs/dir_qa.json
so a second run with the same set of files reuses the previous verdicts
(set --force to re-query).
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SEQ_ROOT = REPO / "art/units_seq"

# gemini-3.1-flash-lite-preview is the latest vision-capable lite model;
# it picks up subtle direction cues (face vs back of head, body lean) more
# reliably than gemini-2.5-flash, which tended to confidently approve
# mirrored frames.
QA_MODEL = "gemini/gemini-3.1-flash-lite-preview"

# v0.0.8.1: per-unit weapon-hand expectations — must match
# tools/art/gen_unit_sequence_atlas.py's WEAPON_HAND_TABLE. Duplicated here
# (rather than imported) so this script stays runnable without pulling the
# heavy generator module.
#
# Format: unit_id -> (weapon_hand, weapon_se_screen_side)
#   weapon_hand: "right" / "left" / "two-handed" / "none"
#   weapon_se_screen_side: where the weapon should appear in the SE view —
#     "screen_left" if held in the right hand of a front-facing character,
#     "screen_right" if left-handed, "centerline" if two-handed.
WEAPON_HAND_TABLE = {
    "h1_squire":           ("right",      "screen_left"),
    "h2_longbow":          ("two-handed", "centerline"),
    "h3_field_priest":     ("right",      "screen_left"),
    "h4_sorceress":        ("right",      "screen_left"),
    "h5_silver_knight":    ("right",      "screen_left"),
    "h6_catapult":         ("none",       "centerline"),
    "h7_gryphon_rider":    ("right",      "screen_left"),
    "h8_crusader_captain": ("right",      "screen_left"),
}


def expected_weapon_side(unit: str, direction: str) -> str:
    """Return 'left'/'right'/'center'/'na' — what side of the canvas the
    weapon should be on for (unit, direction). 'na' = no weapon constraint.

    NE shows the back, so the screen side flips relative to SE.
    """
    info = WEAPON_HAND_TABLE.get(unit)
    if info is None:
        return "na"
    hand, se_side = info
    if hand == "none":
        return "na"
    if direction == "se":
        side = se_side
    elif direction == "ne":
        side = ("screen_right" if se_side == "screen_left"
                else "screen_left" if se_side == "screen_right"
                else "centerline")
    else:
        return "na"   # only se/ne are authored
    return ("left" if side == "screen_left"
            else "right" if side == "screen_right"
            else "center")


# What each authored direction should look like. The strings here go straight
# into the QA prompt, so make them unambiguous.
EXPECTED = {
    "se": (
        "FACING FRONT-RIGHT. The character's FACE is visible (front view), "
        "and they are angled toward the lower-right of the canvas. We see "
        "their FRONT side and their RIGHT side. We see the front of their "
        "torso, their face, and their right shoulder. Body lean is roughly "
        "4-5 o'clock direction."
    ),
    "ne": (
        "FACING BACK-RIGHT (away from camera). The character's BACK is "
        "visible — we should see the back of their head, NOT their face. "
        "They are angled toward the upper-right of the canvas. We see "
        "their BACK side and their RIGHT side. Body lean is roughly 1-2 "
        "o'clock direction."
    ),
}

# Stricter prompt: ask the model to commit to one of four labels and to
# answer THREE independent observable questions (face visible? body angled
# right? mirrored vs intended?) which together let us flag bad frames the
# model would otherwise be too forgiving about.
def build_prompt(direction: str, action: str, frame_idx: int) -> str:
    expected = EXPECTED[direction]
    other = EXPECTED["ne" if direction == "se" else "se"]
    is_se = (direction == "se")
    expected_face = "YES — face/eyes/front of body must be visible" if is_se \
        else "NO — back of head + back of body must be visible, NO face/eyes"
    expected_lean = "RIGHT (lower-right, 4-5 o'clock)" if is_se \
        else "RIGHT (upper-right, 1-2 o'clock)"
    expected_label = "FRONT_RIGHT" if is_se else "BACK_RIGHT"

    return (
        f"You are auditing a single frame of a 2D pixel-art RTS character "
        f"sprite for FACING DIRECTION CORRECTNESS. Be STRICT — borderline "
        f"frames should be flagged, not given the benefit of the doubt.\n\n"
        f"INTENDED for this frame: {expected}\n\n"
        f"Answer these observations independently:\n"
        f"  Q1 (face_visible): Is the character's FACE/EYES visible at all "
        f"in this frame? (Even partial face counts as YES.)\n"
        f"  Q2 (body_lean): Which way does the body lean? RIGHT means the "
        f"body's profile/silhouette tilts toward the viewer's right; LEFT "
        f"means it tilts toward the viewer's left.\n"
        f"  Q3 (weapon_side): If a weapon is visible, which side of the "
        f"image is it on? LEFT or RIGHT or NONE.\n"
        f"  Q4 (mirrored): If you horizontally flipped this image, would "
        f"it look more correct for the INTENDED direction? YES means the "
        f"image is currently mirrored relative to intent.\n\n"
        f"For the INTENDED direction in this frame ({direction.upper()}):\n"
        f"  - face_visible should be: {expected_face}\n"
        f"  - body_lean should be: {expected_lean}\n"
        f"  - mirrored should be: NO (i.e. orientation is correct)\n\n"
        f"Reply with ONLY a JSON object, no markdown:\n"
        f'{{"actual_direction":"FRONT_RIGHT"|"FRONT_LEFT"|"BACK_RIGHT"|'
        f'"BACK_LEFT"|"AMBIGUOUS",'
        f'"face_visible":true|false,"body_lean":"LEFT"|"RIGHT"|"CENTERED",'
        f'"weapon_side":"LEFT"|"RIGHT"|"NONE","mirrored":true|false,'
        f'"matches_expected":true|false,'
        f'"confidence":0..1,"reason":"<15 words"}}\n\n'
        f'Set matches_expected=true if AND ONLY IF '
        f'actual_direction=="{expected_label}" AND mirrored==false AND '
        f'(face_visible matches the INTENDED for this direction).'
    )


def run_cmd(cmd: list[str], timeout: int = 120) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True,
                              timeout=timeout, check=False)
        return proc.returncode, proc.stdout, proc.stderr
    except subprocess.TimeoutExpired as exc:
        return 124, "", f"Timeout: {exc}"


def build_weapon_prompt(unit: str, direction: str, action: str,
                        frame_idx: int) -> str:
    """Prompt the vision model to identify which side of the canvas the
    weapon is on, in absolute screen-space terms (so we can compare to
    expected_weapon_side without relying on the model's understanding of
    "right hand" vs "left hand")."""
    expected_side = expected_weapon_side(unit, direction)
    return (
        f"This is a single frame of a 2D pixel-art game character. Your "
        f"only task is to locate the character's PRIMARY WEAPON (sword, "
        f"bow, staff, lance, hammer, or any held tool) and report which "
        f"SIDE of the image it is on.\n\n"
        f"Reply with ONLY a JSON object:\n"
        f'{{"weapon_visible":true|false,'
        f'"weapon_side":"left"|"right"|"center"|"none",'
        f'"weapon_held_in_hand":"left"|"right"|"both"|"unclear",'
        f'"confidence":0..1,"reason":"<15 words"}}\n\n'
        f'Definitions:\n'
        f'- weapon_side="left":    weapon is in the LEFT third of the canvas\n'
        f'- weapon_side="right":   weapon is in the RIGHT third of the canvas\n'
        f'- weapon_side="center":  weapon crosses the vertical midline\n'
        f'- weapon_side="none":    no weapon visible at all\n'
        f'- weapon_held_in_hand:   which of the CHARACTER\'S hands is holding '
        f'the weapon (the character\'s own perspective, not the viewer\'s).\n\n'
        f'Expected for this frame: weapon_side should be "{expected_side}".\n'
        f'Be strict: if the weapon is roughly centered or unclear, prefer '
        f'"center" over guessing.'
    )


def query_one(image_path: Path, direction: str, action: str,
              frame_idx: int) -> dict:
    prompt = build_prompt(direction, action, frame_idx)
    return _run_query(image_path, prompt, "actual_direction")


def query_weapon(image_path: Path, unit: str, direction: str, action: str,
                 frame_idx: int) -> dict:
    if expected_weapon_side(unit, direction) == "na":
        return {"_skip": "no weapon constraint for this unit/direction"}
    prompt = build_weapon_prompt(unit, direction, action, frame_idx)
    return _run_query(image_path, prompt, "weapon_side")


def _run_query(image_path: Path, prompt: str, key_field: str) -> dict:
    """Shared CLI dispatch + JSON extraction. `key_field` is a hint to the
    regex extractor — it picks the JSON object whose first key is that
    field (avoids false positives if the model emits chatter)."""
    code, out, err = run_cmd([
        "animal-mediakit", "--json", "analyze",
        str(image_path), "--prompt", prompt, "--model", QA_MODEL,
    ], timeout=90)
    if code != 0:
        return {"_error": (err or out).strip()[:200]}
    try:
        data = json.loads(out.strip().splitlines()[-1])
    except Exception:
        return {"_error": "unparsable mediakit output"}
    if data.get("status") != "success":
        return {"_error": data.get("message", "")[:200]}
    response = data.get("metadata", {}).get("response", "")
    pattern = r"\{[^{}]*\"" + re.escape(key_field) + r"\"[^{}]*\}"
    m = re.search(pattern, response, re.DOTALL)
    if not m:
        return {"_error": f"no JSON in response: {response[:120]}"}
    try:
        return json.loads(m.group(0))
    except Exception as exc:
        return {"_error": f"bad JSON {exc}: {m.group(0)[:120]}"}


def parse_key(filename: str) -> tuple[str, str, int] | None:
    """Parse 'attack_se_3.png' -> ('attack', 'se', 3)."""
    stem = filename.rsplit(".", 1)[0]
    m = re.match(r"^([a-z]+)_(se|ne|sw|nw)_(\d+)$", stem)
    if not m:
        return None
    return (m.group(1), m.group(2), int(m.group(3)))


def audit_unit(unit: str, force: bool, skip_weapon: bool = False) -> dict:
    raw_dir = SEQ_ROOT / "human" / unit / "_raw"
    log_dir = SEQ_ROOT / "human" / unit / "_logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    cache_path = log_dir / "dir_qa.json"

    # Cache layout (v0.0.8.1): per-frame entry is now
    #   { "dir": <dir_qa_verdict>, "weapon": <weapon_qa_verdict> }
    # Older v0.0.8 caches stored just the dir verdict at the top level — we
    # auto-upgrade them on read.
    raw_cache: dict = {}
    if cache_path.exists() and not force:
        try:
            raw_cache = json.loads(cache_path.read_text())
        except Exception:
            raw_cache = {}

    cache: dict = {}
    for k, v in raw_cache.items():
        if isinstance(v, dict) and ("dir" in v or "weapon" in v):
            cache[k] = v
        else:
            # Legacy: treat as dir verdict, weapon unset
            cache[k] = {"dir": v, "weapon": None}

    if not raw_dir.exists():
        return {"unit": unit, "error": f"no raw dir: {raw_dir}"}

    files = sorted(raw_dir.glob("*.png"))
    print(f"  {unit}: {len(files)} raw frames")
    bad: list[dict] = []
    ambiguous: list[dict] = []
    n_queried = 0
    n_cached = 0

    for f in files:
        parsed = parse_key(f.name)
        if not parsed:
            continue
        action, direction, frame_idx = parsed
        if direction not in ("se", "ne"):
            continue

        key = f"{action}_{direction}_{frame_idx}"
        entry: dict = cache.get(key, {})
        if "dir" not in entry or entry.get("dir") is None:
            entry["dir"] = query_one(f, direction, action, frame_idx)
            n_queried += 1
            time.sleep(0.4)
            cache[key] = entry
            cache_path.write_text(
                json.dumps(cache, indent=2, ensure_ascii=False))
        else:
            n_cached += 1

        if not skip_weapon and (entry.get("weapon") is None or force):
            wv = query_weapon(f, unit, direction, action, frame_idx)
            entry["weapon"] = wv
            cache[key] = entry
            cache_path.write_text(
                json.dumps(cache, indent=2, ensure_ascii=False))
            if not wv.get("_skip"):
                n_queried += 1
                time.sleep(0.4)

        dir_verdict: dict = entry.get("dir") or {}
        weapon_verdict: dict = entry.get("weapon") or {}

        if dir_verdict.get("_error"):
            print(f"    {key}: dir QA error — {dir_verdict['_error']}")
            ambiguous.append({"key": key, "error": dir_verdict["_error"]})
            continue

        actual = str(dir_verdict.get("actual_direction", "")).upper()
        face_visible = bool(dir_verdict.get("face_visible", False))
        body_lean = str(dir_verdict.get("body_lean", "")).upper()
        mirrored = bool(dir_verdict.get("mirrored", False))
        conf = float(dir_verdict.get("confidence", 0.0))
        reason = str(dir_verdict.get("reason", ""))[:80]

        is_se_intent = (direction == "se")
        expected_face = is_se_intent
        expected_label = "FRONT_RIGHT" if is_se_intent else "BACK_RIGHT"

        rule_violations: list[str] = []
        if face_visible != expected_face:
            rule_violations.append(
                f"face_visible={face_visible} but expected "
                f"{expected_face} for {direction.upper()}")
        if actual not in (expected_label, "AMBIGUOUS"):
            rule_violations.append(f"actual_direction={actual}")
        if mirrored:
            rule_violations.append("model flagged as mirrored")
        if body_lean == "LEFT":
            rule_violations.append("body_lean=LEFT")

        # ─── Weapon-side check ─────────────────────────────────────────
        weapon_log: str = ""
        if (weapon_verdict
                and not weapon_verdict.get("_skip")
                and not weapon_verdict.get("_error")):
            actual_side = str(weapon_verdict.get("weapon_side", "")).lower()
            weapon_visible = bool(weapon_verdict.get("weapon_visible", False))
            wconf = float(weapon_verdict.get("confidence", 0.0))
            expected_side = expected_weapon_side(unit, direction)
            weapon_log = (f"  weapon=({actual_side}, vis={weapon_visible}, "
                          f"exp={expected_side}, conf={wconf:.2f})")

            # Rule: violation iff
            #   - weapon is visible AND
            #   - actual_side disagrees with expected_side AND
            #   - we have meaningful confidence (≥0.5)
            # We treat "center" as ambiguous-pass (the model often picks
            # center for unclear cases — counting that as bad would give
            # too many false positives).
            if (weapon_visible and expected_side != "na"
                    and actual_side not in ("center", expected_side)
                    and wconf >= 0.5):
                rule_violations.append(
                    f"weapon on {actual_side} but expected {expected_side}")

        if rule_violations and conf >= 0.4:
            bad.append({
                "key": key, "action": action, "direction": direction,
                "frame_idx": frame_idx,
                "actual": actual, "confidence": conf, "reason": reason,
                "violations": rule_violations,
            })
            print(f"    BAD  {key}: actual={actual} face={face_visible} "
                  f"lean={body_lean}{weapon_log}")
            print(f"         violations: {'; '.join(rule_violations)}")
        elif actual == "AMBIGUOUS" or rule_violations:
            ambiguous.append({
                "key": key, "actual": actual, "confidence": conf,
                "reason": reason, "violations": rule_violations,
            })
            print(f"    AMB  {key}: {reason}{weapon_log}")
        else:
            print(f"    ok   {key}: {actual} face={face_visible} "
                  f"lean={body_lean}{weapon_log}")

    print(f"  Total: queried={n_queried} cached={n_cached} "
          f"bad={len(bad)} ambiguous={len(ambiguous)}")
    return {"unit": unit, "bad": bad, "ambiguous": ambiguous,
            "cache_path": str(cache_path)}


def auto_regen(unit: str, bad: list[dict]) -> None:
    """Move bad files to .bad.png and call the generator to remake them."""
    if not bad:
        print("  Nothing to regen.")
        return

    raw_dir = SEQ_ROOT / "human" / unit / "_raw"
    for entry in bad:
        key = entry["key"]
        raw_path = raw_dir / f"{key}.png"
        if raw_path.exists():
            target = raw_path.with_suffix(".bad.png")
            # If we already moved one before, don't overwrite the .bad
            # archive — append a counter so successive regen attempts
            # keep their history.
            n = 1
            while target.exists():
                n += 1
                target = raw_path.with_suffix(f".bad{n}.png")
            raw_path.rename(target)
            print(f"  archived {raw_path.name} -> {target.name}")

    # Group by (action, dir) and call the generator with --only-action /
    # --only-dir filters so we don't accidentally re-touch good frames.
    by_pair: dict[tuple[str, str], list[dict]] = {}
    for entry in bad:
        by_pair.setdefault((entry["action"], entry["direction"]), []).append(entry)

    gen_script = REPO / "tools/art/gen_unit_sequence_atlas.py"
    for (action, direction), entries in by_pair.items():
        # The generator regenerates every frame for the given action + dir
        # whose raw file is missing (which it is, because we just moved them
        # to .bad.png). Frames not in the bad list still have their raw
        # files in place and will be skipped.
        cmd = [
            "python3", str(gen_script),
            "--unit", unit,
            "--stages", "generate",
            "--only-action", action,
            "--only-dir", direction,
        ]
        print(f"  exec: {' '.join(cmd)}")
        code, out, err = run_cmd(cmd, timeout=900)
        sys.stdout.write(out)
        if err:
            sys.stderr.write(err)
        if code != 0:
            print(f"  GENERATOR FAILED for ({action}, {direction})")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--unit", required=True, help="unit id, e.g. h1_squire")
    parser.add_argument("--force", action="store_true",
                        help="ignore cached verdicts; re-query every frame")
    parser.add_argument("--auto-regen", action="store_true",
                        help="after audit, archive bad frames and "
                             "regenerate them via gen_unit_sequence_atlas.py")
    parser.add_argument("--also-process-pack", action="store_true",
                        help="if --auto-regen, also run process+pack stages "
                             "after regeneration")
    parser.add_argument("--skip-weapon", action="store_true",
                        help="skip the weapon-side check (only audit "
                             "facing direction). Useful for units with "
                             "ambiguous weapon visibility, like priests at "
                             "idle holding the staff vertically.")
    args = parser.parse_args()

    print(f"\n=== Audit {args.unit} ===")
    result = audit_unit(args.unit, args.force, skip_weapon=args.skip_weapon)

    if "error" in result:
        sys.stderr.write(f"ERROR: {result['error']}\n")
        sys.exit(1)

    bad = result.get("bad", [])
    if bad:
        print(f"\n  {len(bad)} bad frames found:")
        # Print copy-pasteable regen suggestions grouped by (action, dir)
        by_pair: dict[tuple[str, str], list[str]] = {}
        for e in bad:
            by_pair.setdefault((e["action"], e["direction"]),
                              []).append(e["key"])
        for (action, direction), keys in sorted(by_pair.items()):
            print(f"    [{action}/{direction}]: {', '.join(keys)}")
        print()

        if args.auto_regen:
            print("=== Auto-regen ===")
            auto_regen(args.unit, bad)
            if args.also_process_pack:
                print("\n=== Process + pack ===")
                gen_script = REPO / "tools/art/gen_unit_sequence_atlas.py"
                code, out, err = run_cmd([
                    "python3", str(gen_script),
                    "--unit", args.unit,
                    "--stages", "process,pack",
                ], timeout=180)
                sys.stdout.write(out)
                if err:
                    sys.stderr.write(err)
        else:
            print("  Re-run with --auto-regen to archive and recreate the "
                  "above frames automatically.")
    else:
        print(f"\n  All authored frames pass the direction check.")


if __name__ == "__main__":
    main()
