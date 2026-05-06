#!/usr/bin/env python3
"""T103.2 — Generate animation frames for the 8 Iron Pact human units.

Pipeline:
  1. animal-mediakit generate image (gemini-3.1-flash-image-preview)
     - Uses per-unit description + per-action pose prompt
     - Asks for PURE WHITE background (gemini ignores "transparent" so we chroma-key in post)
  2. imagemagick post-process: white -> alpha, trim to character bounding box, save as PNG32
  3. animal-mediakit analyze (gemini-2.5-flash) for visual QA scoring
  4. Regenerate frames whose overall_score <= 3 (max 1 retry per frame)

Outputs to art/units/human/, leaves art/_references/units/ untouched.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path

REPO = Path("/Users/happyelements/game")
OUT_DIR = REPO / "art/units/human"
OUT_DIR.mkdir(parents=True, exist_ok=True)
LOG_DIR = OUT_DIR / "_logs"
LOG_DIR.mkdir(exist_ok=True)
TMP_DIR = OUT_DIR / "_raw"   # store the gemini-output JPEG-in-PNG-shell here
TMP_DIR.mkdir(exist_ok=True)

GEN_MODEL = "gemini/gemini-3.1-flash-image-preview"
QA_MODEL = "gemini/gemini-2.5-flash"

STYLE_PREAMBLE = (
    "2D pixel art, 32-bit retro game aesthetic, 32-color palette, 1-2px clean outlines, "
    "no anti-aliasing, top-down isometric 45° view, single 45° upper-left light source. "
    "Iron Pact Human Kingdom style: steel armor, royal blue cloth, silver-white highlights, "
    "medieval knight aesthetic, 3-4 head heights cute proportion."
)

BG_INSTRUCTION = (
    "PURE PLAIN WHITE BACKGROUND (RGB 255,255,255), completely flat solid white, "
    "no pattern, no shadow on background, no checkerboard, no gradient. "
    "Single character isolated and centered on plain white background."
)

# ---------------------------------------------------------------------------
# Per-unit descriptions (from analyzing the actual locked baselines in T103.1)
# ---------------------------------------------------------------------------
UNITS: dict[str, str] = {
    "h1_squire": (
        "Iron Pact human squire, rounded brown helmet, brown leather armor over a tattered "
        "blue tunic, brown boots, silver pauldrons, short silver-bladed sword in right hand. "
        "Earthy brown / worn blue / metallic silver palette. Unmounted humanoid."
    ),
    "h2_longbow": (
        "Iron Pact human longbow archer, dark brown hooded tunic with prominent blue tabard "
        "and light-colored crest, brown leather garments, silver pauldrons + bracers + knee "
        "guards, holding a brown recurve longbow, quiver of arrows on back. Unmounted."
    ),
    "h3_field_priest": (
        "Iron Pact human field priest, silver armor over white robes with blue and gold trim, "
        "prominent gold cross emblem on chest, short brown hair, no helmet, holding a wooden "
        "staff topped with a glowing blue crystal in one hand and a yellow glow of holy "
        "energy in the other. Unmounted."
    ),
    "h4_sorceress": (
        "Iron Pact human sorceress, blue robes, matching wide-brimmed wizard hat with feather, "
        "hints of grey armor beneath robes, twisted staff crowned with a glowing blue orb and "
        "floating crystal, blue magical sparkles around her free hand. Blue / brown / silver "
        "palette. Unmounted."
    ),
    "h5_silver_knight": (
        "Iron Pact human silver knight on horseback. Knight wears full silver-grey plate armor, "
        "classic closed helmet, royal blue cloth accents, wielding a sword, carrying a shield. "
        "Brown warhorse with royal blue caparison. Mounted unit, larger silhouette."
    ),
    "h6_catapult": (
        "Iron Pact siege catapult: brown wooden wheeled catapult, sturdy frame reinforced with "
        "dark grey metal bands, visible gears, throwing arm ending in a small scoop, blue "
        "pennant with white heraldic lion attached. Mechanical siege engine, no human visible."
    ),
    "h7_gryphon_rider": (
        "Iron Pact human gryphon rider: fully-armored knight in silver plate with blue surcoat "
        "and helmet plume, wielding a blue-and-silver lance, mounted on a majestic griffin "
        "with brown fur and feathers, orange beak, silver barding and blue cloth with kingdom "
        "symbol. Flying mount unit, large silhouette."
    ),
    "h8_crusader_captain": (
        "Iron Pact human crusader captain, heavily armored knight in silver-and-gold plate, "
        "blue and white surcoat bearing a prominent red cross, full-face helmet with white "
        "feather plume, wielding a large glowing war hammer. Unmounted, commanding pose."
    ),
}

# ---------------------------------------------------------------------------
# Per-action pose prompts — for catapult, "human" actions become mechanical.
# ---------------------------------------------------------------------------
ACTION_POSES: dict[str, list[tuple[str, str]]] = {
    # action_key: [ (frame_suffix_or_empty, pose_description), ... ]
    "idle": [
        ("", "Idle stance, neutral standing pose with weapon held at side, slight breathing "
             "animation pose, character facing front."),
    ],
    "walk": [
        ("0", "Walking pose, frame 0 of 4 — feet together, mid-step starting position, weight "
              "centered, weapon held at side."),
        ("1", "Walking pose, frame 1 of 4 — right leg lifted forward and bent at knee, left arm "
              "swinging forward as counterbalance, mid-stride."),
        ("2", "Walking pose, frame 2 of 4 — feet passing through each other, opposite stride "
              "from frame 1, weapon swinging slightly."),
        ("3", "Walking pose, frame 3 of 4 — left leg forward fully extended planting heel, right "
              "arm forward, mid-stride completion."),
    ],
    "attack": [
        ("0", "Attack windup, frame 0 of 4 — weapon pulled back, arm cocked, body coiled, "
              "weight on back foot, preparing to strike."),
        ("1", "Attack windup peak, frame 1 of 4 — weapon at maximum windup behind/above head, "
              "torso twisted, full tension."),
        ("2", "Attack hit, frame 2 of 4 — weapon swinging forward at impact point, arm fully "
              "extended, weight shifted to front foot, motion blur lines."),
        ("3", "Attack recovery, frame 3 of 4 — weapon past hit point, arm following through, "
              "body returning to balanced stance."),
    ],
    "death": [
        ("", "Death pose, character fallen and lying flat on the ground, sprawled, weapon "
             "dropped beside them, eyes closed, defeated."),
    ],
}

# Catapult-specific overrides (mechanical, no walking, "attack" = firing)
CATAPULT_POSES: dict[str, list[tuple[str, str]]] = {
    "idle": [
        ("", "Catapult at rest, throwing arm in lowered loaded position, wheels still, banner "
             "drooping slightly."),
    ],
    "walk": [
        ("0", "Catapult slowly rolling forward, frame 0 of 4 — wheels in starting position, "
              "frame stable, banner still."),
        ("1", "Catapult rolling forward, frame 1 of 4 — wheels rotated 90°, slight tilt forward."),
        ("2", "Catapult rolling forward, frame 2 of 4 — wheels rotated 180°, banner streaming back."),
        ("3", "Catapult rolling forward, frame 3 of 4 — wheels rotated 270°, frame slightly bouncing."),
    ],
    "attack": [
        ("0", "Catapult firing windup, frame 0 of 4 — throwing arm cranking back, ropes taut, "
              "operator pulling lever."),
        ("1", "Catapult firing windup peak, frame 1 of 4 — throwing arm fully cocked back at "
              "maximum tension, payload visible in scoop."),
        ("2", "Catapult firing release, frame 2 of 4 — throwing arm whipping forward, payload "
              "launching, motion lines, dust kick-up."),
        ("3", "Catapult firing recovery, frame 3 of 4 — throwing arm at full extension forward, "
              "ropes slack, smoke/dust trailing."),
    ],
    "death": [
        ("", "Destroyed catapult, frame collapsed and broken on the ground, throwing arm "
             "snapped, wheels off, banner torn, smoke wisps."),
    ],
}

# Mounted-unit "death" tweaks — knight/gryphon/horse fallen
MOUNTED_DEATH = (
    "Death pose, mount and rider both collapsed on the ground, mount lying on its side, "
    "rider sprawled beside the mount, weapon dropped, defeated."
)

# ---------------------------------------------------------------------------
@dataclass
class FrameSpec:
    unit: str
    action: str
    frame_suffix: str  # "" or "0".."3"
    pose: str

    @property
    def filename(self) -> str:
        if self.frame_suffix:
            return f"{self.unit}_{self.action}_{self.frame_suffix}.png"
        return f"{self.unit}_{self.action}.png"


def build_frame_specs() -> list[FrameSpec]:
    specs: list[FrameSpec] = []
    for unit in UNITS:
        action_table = CATAPULT_POSES if unit == "h6_catapult" else ACTION_POSES
        for action, poses in action_table.items():
            for suffix, pose in poses:
                # Mounted units get adjusted death pose
                if action == "death" and unit in {"h5_silver_knight", "h7_gryphon_rider"} \
                   and unit != "h6_catapult":
                    pose = MOUNTED_DEATH
                specs.append(FrameSpec(unit=unit, action=action, frame_suffix=suffix, pose=pose))
    return specs


def build_prompt(spec: FrameSpec) -> str:
    desc = UNITS[spec.unit]
    return (
        f"{STYLE_PREAMBLE} {BG_INSTRUCTION} "
        f"Character: {desc} "
        f"Action: {spec.pose} "
        f"32x32 sprite proportions for infantry / 48x48 for mounted / 64x48 for siege engine. "
        f"Single character (or single mount+rider, or single machine) centered on the canvas, "
        f"isolated on plain white background, no other figures, no scenery."
    )


def run_cmd(cmd: list[str], timeout: int = 180) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(
            cmd, capture_output=True, text=True, timeout=timeout, check=False
        )
        return proc.returncode, proc.stdout, proc.stderr
    except subprocess.TimeoutExpired as exc:
        return 124, "", f"Timeout after {timeout}s: {exc}"


def gen_one(spec: FrameSpec) -> dict:
    """Generate a single raw frame (gemini output, white background, JPEG-in-PNG)."""
    raw_path = TMP_DIR / spec.filename
    prompt = build_prompt(spec)
    code, out, err = run_cmd([
        "animal-mediakit", "--json", "generate", "image",
        prompt,
        "--model", GEN_MODEL,
        "-o", str(raw_path),
    ], timeout=180)
    if code != 0:
        return {"ok": False, "stage": "gen", "msg": (err or out).strip()[:300]}
    try:
        data = json.loads(out.strip().splitlines()[-1])
    except Exception:
        return {"ok": False, "stage": "gen", "msg": f"unparsable JSON: {out[:200]}"}
    if data.get("status") != "success":
        return {"ok": False, "stage": "gen", "msg": data.get("message", "unknown")[:300]}
    if not raw_path.exists():
        return {"ok": False, "stage": "gen", "msg": "output file missing"}
    return {"ok": True, "stage": "gen", "raw": str(raw_path),
            "duration_ms": data.get("duration_ms", 0)}


def post_process(spec: FrameSpec) -> dict:
    """Convert white -> alpha and trim. Output to art/units/human/<filename>.png."""
    raw_path = TMP_DIR / spec.filename
    final_path = OUT_DIR / spec.filename
    code, out, err = run_cmd([
        "magick", str(raw_path),
        "-fuzz", "8%",
        "-transparent", "white",
        "-trim", "+repage",
        "PNG32:" + str(final_path),
    ], timeout=30)
    if code != 0:
        return {"ok": False, "stage": "post", "msg": (err or out).strip()[:300]}
    if not final_path.exists():
        return {"ok": False, "stage": "post", "msg": "alpha PNG missing"}
    return {"ok": True, "stage": "post", "final": str(final_path)}


def qa_one(spec: FrameSpec) -> dict:
    """Run analyze on the final PNG and parse a JSON score."""
    final_path = OUT_DIR / spec.filename
    desc = UNITS[spec.unit]
    qa_prompt = (
        f"This pixel art image should depict: {desc.strip()} "
        f"Action: {spec.action}"
        + (f" frame {spec.frame_suffix}" if spec.frame_suffix else "")
        + ". "
        f"Score each criterion 1-5 (5=perfect): "
        f"(a) pixel_art: is it 32-bit pixel-art style? "
        f"(b) character_match: does the character match the description above (armor, "
        f"colors, weapon, silhouette)? "
        f"(c) pose_match: does the pose clearly convey '{spec.action}"
        + (f" frame {spec.frame_suffix}" if spec.frame_suffix else "")
        + f"' ({spec.pose[:80]})? "
        f"(d) background_clean: is the background fully transparent / cleanly cut out? "
        f"(e) overall: averaging the above, overall usability for a Godot RTS sprite. "
        f"Respond with ONLY a JSON object: "
        f'{{"pixel_art":N,"character_match":N,"pose_match":N,"background_clean":N,"overall":N,"notes":"..."}}'
    )
    code, out, err = run_cmd([
        "animal-mediakit", "--json", "analyze",
        str(final_path),
        "--prompt", qa_prompt,
        "--model", QA_MODEL,
    ], timeout=120)
    if code != 0:
        return {"ok": False, "stage": "qa", "msg": (err or out).strip()[:300]}
    try:
        data = json.loads(out.strip().splitlines()[-1])
    except Exception:
        return {"ok": False, "stage": "qa", "msg": f"unparsable JSON: {out[:200]}"}
    if data.get("status") != "success":
        return {"ok": False, "stage": "qa", "msg": data.get("message", "")[:300]}
    response = data.get("metadata", {}).get("response", "")
    # Strip markdown code fences if present
    m = re.search(r"\{[^{}]*\"overall\"[^{}]*\}", response, re.DOTALL)
    if not m:
        return {"ok": False, "stage": "qa", "msg": f"no JSON in: {response[:200]}"}
    try:
        scores = json.loads(m.group(0))
    except Exception as exc:
        return {"ok": False, "stage": "qa", "msg": f"bad JSON {exc}: {m.group(0)[:200]}"}
    return {"ok": True, "stage": "qa", "scores": scores}


def process_spec(spec: FrameSpec, attempt: int = 1) -> dict:
    print(f"[{spec.filename}] attempt={attempt} ... ", end="", flush=True)
    g = gen_one(spec)
    if not g["ok"]:
        print(f"GEN FAIL: {g['msg']}")
        return {"spec": spec, "stage": "gen", "ok": False, "error": g["msg"]}
    p = post_process(spec)
    if not p["ok"]:
        print(f"POST FAIL: {p['msg']}")
        return {"spec": spec, "stage": "post", "ok": False, "error": p["msg"]}
    q = qa_one(spec)
    if not q["ok"]:
        print(f"QA FAIL: {q['msg']}")
        # Don't fail the whole frame on QA-only failure; treat as score=3
        return {"spec": spec, "stage": "qa", "ok": True, "scores":
                {"pixel_art": 3, "character_match": 3, "pose_match": 3,
                 "background_clean": 3, "overall": 3,
                 "notes": f"QA error: {q['msg']}"}}
    scores = q["scores"]
    print(f"OK overall={scores.get('overall')} chr={scores.get('character_match')} "
          f"pose={scores.get('pose_match')} bg={scores.get('background_clean')}")
    return {"spec": spec, "stage": "done", "ok": True, "scores": scores}


def main():
    specs = build_frame_specs()
    print(f"Total frames: {len(specs)}")
    results: list[dict] = []
    started = 0
    for spec in specs:
        started += 1
        r = process_spec(spec, attempt=1)
        # Retry once if QA overall <= 3
        if r.get("ok") and r.get("scores", {}).get("overall", 0) <= 3:
            print(f"  -> regen (overall={r['scores'].get('overall')})")
            r2 = process_spec(spec, attempt=2)
            if r2.get("ok") and r2.get("scores", {}).get("overall", 0) >= \
                    r.get("scores", {}).get("overall", 0):
                r = r2
                r["regen"] = True
        results.append(r)
        # Brief pause to be kind to the API
        time.sleep(0.5)

    # Tally
    completed = sum(1 for r in results if r["ok"])
    failed = sum(1 for r in results if not r["ok"])
    flagged = sum(1 for r in results if r["ok"] and r.get("scores", {}).get("overall", 0) <= 3)
    high_score = sum(1 for r in results if r["ok"] and r.get("scores", {}).get("overall", 0) >= 4)

    summary = {
        "total": len(specs),
        "started": started,
        "completed": completed,
        "failed": failed,
        "flagged_low_score": flagged,
        "high_score": high_score,
        "details": [
            {
                "file": r["spec"].filename,
                "ok": r["ok"],
                "stage": r["stage"],
                "scores": r.get("scores"),
                "error": r.get("error"),
                "regen": r.get("regen", False),
            }
            for r in results
        ],
    }
    summary_path = LOG_DIR / "t103_2_summary.json"
    summary_path.write_text(json.dumps(summary, indent=2, ensure_ascii=False))
    print(f"\n=== Summary ===")
    print(f"Total: {summary['total']}, Completed: {completed}, Failed: {failed}, "
          f"High-score (>=4): {high_score}, Flagged (<=3): {flagged}")
    print(f"Wrote: {summary_path}")


if __name__ == "__main__":
    main()
