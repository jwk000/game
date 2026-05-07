#!/usr/bin/env python3
"""v0.0.8 — Stub generator for per-unit sound effects.

Goal:
  Given a unit_id, produce four .ogg files:
    audio/sfx/units/{race}/{unit_id}_attack.ogg
    audio/sfx/units/{race}/{unit_id}_hit.ogg
    audio/sfx/units/{race}/{unit_id}_death.ogg
    audio/sfx/units/{race}/{unit_id}_footstep.ogg

Status:
  animal-mediakit (v0.0.8) does NOT expose an audio generation command —
  the gateway only carries image/video/lipsync models today. Until a
  decent audio model is wired in, this script:

    1. Confirms the destination directory exists / creates it.
    2. Prints the prompt that we WOULD send when audio gen is available,
       so the prompt library lives next to the rest of the pipeline.
    3. Optionally creates a 0.1 s silence placeholder so Godot's
       AudioStreamPlayer can resolve the resource without crashing.
       (Off by default — silence files are worse than missing files,
       which AudioManager handles gracefully.)

Once an audio model lands (e.g. ElevenLabs SFX, Stable Audio Open, ...) :
  * Implement `gen_one_sfx(prompt, out_path, model)` that calls the
    real CLI and writes a 22-44 kHz mono .ogg to out_path.
  * Set ENABLE_REAL_GEN = True at the top of this file.
  * Re-run.

Run:
  tools/audio/gen_unit_sfx.py --unit h1_squire
  tools/audio/gen_unit_sfx.py --all
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SFX_ROOT = REPO / "audio/sfx/units"

ENABLE_REAL_GEN = False    # flip when audio gen is available

# Per-unit sfx prompts. Keep them short and grounded in the unit's identity
# from docs/03-units-races/units-art-spec.md so they read as "this is *that*
# unit hitting/dying" rather than generic library cues.
PROMPTS = {
    "h1_squire": {
        "attack":   "short metallic sword swoosh through air, ~0.3s, mono, "
                    "no music, no voice",
        "hit":      "metal blade striking leather + metal armor, sharp impact "
                    "with brief ring, ~0.3s",
        "death":    "armored body collapsing on dirt, metal armor clatter + "
                    "wooden shield drop, ~0.7s",
        "footstep": "single boot footstep on packed earth, soft thud, ~0.15s",
    },
    "h2_longbow": {
        "attack":   "bowstring release, sharp twang followed by arrow whoosh, "
                    "~0.4s",
        "hit":      "arrow striking leather armor, dull thud + brief shake, "
                    "~0.25s",
        "death":    "wooden bow snapping then body falling on grass, ~0.8s",
        "footstep": "soft footstep on dry grass / forest floor, ~0.15s",
    },
    "h3_field_priest": {
        "attack":   "soft choir hum + small chime as healing spell casts, "
                    "~0.5s",
        "hit":      "muffled blow on cloth and chainmail underneath, ~0.3s",
        "death":    "soft sigh + cloth and metal cross hitting ground, "
                    "ethereal fade, ~0.9s",
        "footstep": "very light footstep on stone (sandals), ~0.15s",
    },
    "h4_sorceress": {
        "attack":   "icy crystalline whoosh, frost spell release, ~0.4s",
        "hit":      "shattering glass-like impact with brief magical shimmer, "
                    "~0.3s",
        "death":    "cloth fall + crystal staff cracking on stone, dissipating "
                    "magical hum, ~1.0s",
        "footstep": "soft fabric-on-stone footstep, very light, ~0.15s",
    },
    "h5_silver_knight": {
        "attack":   "heavy two-handed sword swing, deep whoosh + cloth flap, "
                    "~0.45s",
        "hit":      "heavy armor thunk, deep metallic ring, ~0.35s",
        "death":    "horse whinnying + heavy plate crash on ground + sword "
                    "clatter, ~1.2s",
        "footstep": "horse hoof on dirt, heavy thud, ~0.18s",
    },
    "h6_catapult": {
        "attack":   "thick rope releasing tension + wooden arm whip + boulder "
                    "launch, ~0.6s",
        "hit":      "wooden frame creaking under impact, planks splitting, "
                    "~0.4s",
        "death":    "catapult collapsing, beams snapping, wheel rolling away, "
                    "~1.5s",
        "footstep": "heavy wooden cart wheel rolling on dirt, half-rotation, "
                    "~0.25s",
    },
    "h7_gryphon_rider": {
        "attack":   "gryphon screech short + lance whoosh + plate clank, "
                    "~0.5s",
        "hit":      "feathered body taking blow, muffled metal thud + brief "
                    "screech, ~0.4s",
        "death":    "long gryphon screech + heavy wing-and-armor crash on "
                    "ground, ~1.4s",
        "footstep": "wing flap (this unit is flying — \"footstep\" plays once "
                    "per air-stride), ~0.2s",
    },
    "h8_crusader_captain": {
        "attack":   "heavy hammer swing through air, deep whoosh + holy hum, "
                    "~0.55s",
        "hit":      "warhammer impact on plate, low boom + bright reverb, "
                    "~0.5s",
        "death":    "heavy plate body collapsing + hammer head dropping with "
                    "metallic resonance, ~1.3s",
        "footstep": "heavy plated boot on stone, deep clank, ~0.2s",
    },
}


def gen_one_sfx(prompt: str, out_path: Path, model: str = "stub") -> bool:
    """Placeholder for the real audio-gen invocation.

    When ENABLE_REAL_GEN flips True, dispatch to e.g.

        animal-mediakit generate audio "$prompt" --duration 0.5 -o "$out"

    or whatever the eventual CLI is. For now: log + return False.
    """
    if not ENABLE_REAL_GEN:
        return False
    raise NotImplementedError(
        "Real audio generation not wired up yet — set ENABLE_REAL_GEN once "
        "the CLI command exists."
    )


def race_for(unit_id: str) -> str:
    if unit_id.startswith("h"):
        return "human"
    if unit_id.startswith("o"):
        return "orc"
    if unit_id.startswith("u"):
        return "undead"
    return "neutral"


def main():
    parser = argparse.ArgumentParser(description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--unit", help="single unit id, e.g. h1_squire")
    parser.add_argument("--all", action="store_true",
                        help="all units in PROMPTS dict")
    parser.add_argument("--print-prompts", action="store_true",
                        help="just print the prompts that would be used")
    args = parser.parse_args()

    if args.unit:
        units = [args.unit]
    elif args.all or args.print_prompts:
        units = sorted(PROMPTS.keys())
    else:
        sys.stderr.write("Specify --unit or --all (or --print-prompts)\n")
        sys.exit(2)

    if args.print_prompts:
        # Easy export so prompts can live in the docs.
        out: dict = {}
        for u in units:
            if u not in PROMPTS:
                continue
            out[u] = PROMPTS[u]
        print(json.dumps(out, indent=2, ensure_ascii=False))
        return

    for u in units:
        if u not in PROMPTS:
            print(f"WARNING: no prompt set for {u}, skipping")
            continue
        race = race_for(u)
        race_dir = SFX_ROOT / race
        race_dir.mkdir(parents=True, exist_ok=True)
        for kind, prompt in PROMPTS[u].items():
            out_path = race_dir / f"{u}_{kind}.ogg"
            ok = gen_one_sfx(prompt, out_path)
            if ok:
                print(f"  GEN {out_path.name}: ok")
            else:
                print(f"  STUB {out_path.name} (would say: {prompt[:60]}...)")
    print("\n(Real generation disabled — this is a stub. See docstring at top "
          "of file for the toggle.)")


if __name__ == "__main__":
    main()
