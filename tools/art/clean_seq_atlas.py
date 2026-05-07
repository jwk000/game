#!/usr/bin/env python3
"""v0.0.8 — Clean stale / abandoned files from a sequence-atlas unit dir.

What it removes (default = ALL of these):

  1. *.bad*.png + *.bad*.png.import in _raw/
     Old AI-generated frames that were superseded by re-runs (typically
     an attack frame the user flagged as wrong-facing). They live next to
     the current good copies and never enter the pipeline again.

  2. _raw/{action}_sw_*.png  +  _raw/{action}_nw_*.png  (and .import)
     Pre-v0.0.8 leftovers from the 4-direction era. v0.0.8 only authors
     SE+NE; SW/NW are runtime-mirrored. Any sw/nw raw files lingering
     are pure noise.

  3. _raw_cell/*.png + .import
     Per-frame transparent-cropped intermediate PNGs the `process` stage
     produces on its way to atlas.png. Re-derivable from _raw/ on demand
     (`--stages process,pack`). Safe to delete after a successful pack.

  4. _logs/*.bad.png  &c
     Old direction-sanity sheets and QA reports past their useful life
     (*not* the latest sheet, which we keep).

What it KEEPS:

  - _raw/{idle,walk,attack,death}_{se,ne}_N.png       (current authored set)
  - _raw/.../*.png.import                              (matching imports)
  - atlas.png + atlas.json + atlas.png.import          (the cooked product)
  - _logs/summary.json + dir_qa.json + the most-recent directions_*.png
  - .godot/ caches are NOT touched (they belong to the engine — let
    Godot manage them via gen_unit_sequence_atlas.py's pack-time hook)

Usage:

    tools/art/clean_seq_atlas.py --unit h1_squire             # dry-run
    tools/art/clean_seq_atlas.py --unit h1_squire --apply     # actually delete
    tools/art/clean_seq_atlas.py --all --apply
    tools/art/clean_seq_atlas.py --unit h1_squire --apply \\
        --skip cells                                          # keep _raw_cell

Categories you can --skip (cumulative; default = none skipped):

    bad      — the *.bad*.png archives
    legacy   — sw/nw raw files
    cells    — _raw_cell/ intermediates
    logs     — superseded log files

Why a script vs `rm`? Because the .png.import sidecar files are easy to
forget, and leaving them around makes Godot complain about dangling
import references on next start. The script keeps the pairs in sync.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SEQ_ROOT = REPO / "art/units_seq"

# Authored direction set — anything else under _raw/ that matches the
# {action}_{dir}_{idx} naming is legacy.
AUTHORED_DIRS = {"se", "ne"}
LEGACY_DIRS = {"sw", "nw"}

ACTION_NAMES = {"idle", "walk", "attack", "death"}


def discover_unit_dirs() -> list[Path]:
    """Find every art/units_seq/<race>/<unit>/ that has a _raw/ subdir."""
    out: list[Path] = []
    if not SEQ_ROOT.exists():
        return out
    for race_dir in SEQ_ROOT.iterdir():
        if not race_dir.is_dir() or race_dir.name == "_logs":
            continue
        for unit_dir in race_dir.iterdir():
            if not unit_dir.is_dir():
                continue
            if (unit_dir / "_raw").exists():
                out.append(unit_dir)
    return sorted(out)


def collect_targets(unit_dir: Path, skip: set[str]) -> list[tuple[str, Path]]:
    """Return [(category, path), ...] for every file we want to delete.

    Why include category in the tuple? Lets the caller log nice grouped
    summaries and lets --skip work without re-walking.
    """
    targets: list[tuple[str, Path]] = []
    raw_dir = unit_dir / "_raw"
    cell_dir = unit_dir / "_raw_cell"
    log_dir = unit_dir / "_logs"

    # 1. Old AI-generated archive files (*.bad*.png + .import)
    if "bad" not in skip and raw_dir.exists():
        for p in raw_dir.iterdir():
            name = p.name
            # Match: foo.bad.png, foo.bad2.png, foo.bad.png.import, etc.
            if ".bad" not in name:
                continue
            # Be a bit defensive — only match files that have ".bad"
            # followed by digits-or-nothing then .png(.import)
            stem = name
            if stem.endswith(".png.import"):
                stem = stem[:-len(".png.import")]
            elif stem.endswith(".png"):
                stem = stem[:-len(".png")]
            else:
                continue
            # stem now ends with ".bad" or ".bad<N>"
            if ".bad" in stem:
                targets.append(("bad", p))

    # 2. Legacy sw/nw raw files (and their .import sidecars)
    if "legacy" not in skip and raw_dir.exists():
        for p in raw_dir.iterdir():
            name = p.name
            if not (name.endswith(".png") or name.endswith(".png.import")):
                continue
            # Skip .bad files — handled above (don't double-count)
            if ".bad" in name:
                continue
            stem = name
            if stem.endswith(".png.import"):
                stem = stem[:-len(".png.import")]
            elif stem.endswith(".png"):
                stem = stem[:-len(".png")]
            # Parse {action}_{dir}_{idx}
            parts = stem.split("_")
            if len(parts) >= 3 and parts[0] in ACTION_NAMES:
                # The direction token is between action and frame index.
                # It's always the second-to-last token regardless of action
                # name length (idle/walk/attack/death are all single tokens).
                direction = parts[-2]
                if direction in LEGACY_DIRS:
                    targets.append(("legacy", p))

    # 3. _raw_cell/ intermediates (everything inside)
    if "cells" not in skip and cell_dir.exists():
        for p in cell_dir.iterdir():
            if p.is_file():
                targets.append(("cells", p))

    # 4. Stale logs — keep latest direction sheet, summary, qa cache.
    # IMPORTANT: every PNG kept must also have its .png.import kept,
    # otherwise Godot re-imports on next launch (wasteful + spammy).
    if "logs" not in skip and log_dir.exists():
        kept_pngs = {
            "directions_all.png",
            "directions_idle.png",
            "directions_walk.png",
            "directions_attack.png",
            "directions_death.png",
        }
        keep = {
            "summary.json",            # latest pipeline summary
            "dir_qa.json",             # cached QA verdicts (worth keeping)
            "qa_scores.json",          # earlier QA, harmless to keep
        } | kept_pngs | {p + ".import" for p in kept_pngs}
        for p in log_dir.iterdir():
            if p.is_file() and p.name not in keep:
                targets.append(("logs", p))

    return targets


def delete_with_pair(path: Path, dry_run: bool) -> bool:
    """Delete a file. If it's a .png and a sibling .png.import exists,
    delete that too — keeping the import database from showing dangling
    references. Returns True if (would have) actually unlinked something.
    """
    deleted_any = False
    if not path.exists():
        return False
    if dry_run:
        return True
    try:
        path.unlink()
        deleted_any = True
    except OSError as exc:
        sys.stderr.write(f"  WARN: failed to delete {path}: {exc}\n")
    # If we deleted a .png, also drop the matching .png.import (so users
    # who pass a single-file path don't have to know about the sidecar).
    if path.name.endswith(".png"):
        sidecar = path.with_suffix(".png.import")
        if sidecar.exists():
            try:
                sidecar.unlink()
                deleted_any = True
            except OSError:
                pass
    return deleted_any


def fmt_bytes(n: int) -> str:
    units = ["B", "KB", "MB", "GB"]
    f = float(n)
    for u in units:
        if f < 1024:
            return f"{f:.1f} {u}"
        f /= 1024
    return f"{f:.1f} TB"


def clean_unit(unit_dir: Path, skip: set[str], apply: bool) -> dict:
    label = f"{unit_dir.parent.name}/{unit_dir.name}"
    print(f"\n=== {label} ===")
    targets = collect_targets(unit_dir, skip)
    if not targets:
        print("  nothing to clean")
        return {"unit": label, "deleted": 0, "bytes": 0}

    # Group + summarise
    by_cat: dict[str, list[Path]] = {}
    total_bytes = 0
    for cat, p in targets:
        by_cat.setdefault(cat, []).append(p)
        try:
            total_bytes += p.stat().st_size
        except OSError:
            pass

    for cat in ("bad", "legacy", "cells", "logs"):
        files = by_cat.get(cat, [])
        if not files:
            continue
        cat_bytes = sum((f.stat().st_size for f in files
                          if f.exists()), 0)
        print(f"  [{cat}] {len(files)} files, {fmt_bytes(cat_bytes)}")
        for f in sorted(files)[:5]:
            print(f"    - {f.relative_to(unit_dir)}")
        if len(files) > 5:
            print(f"    ... and {len(files) - 5} more")

    print(f"  TOTAL: {len(targets)} files, {fmt_bytes(total_bytes)}")
    if not apply:
        print("  (dry-run; pass --apply to actually delete)")
        return {"unit": label, "deleted": 0, "bytes": total_bytes,
                "would_delete": len(targets)}

    # Apply.
    deleted = 0
    for _cat, p in targets:
        if delete_with_pair(p, dry_run=False):
            deleted += 1
    print(f"  deleted {deleted} files, freed {fmt_bytes(total_bytes)}")
    return {"unit": label, "deleted": deleted, "bytes": total_bytes}


def main():
    parser = argparse.ArgumentParser(description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--unit", help="single unit_id, e.g. h1_squire")
    parser.add_argument("--all", action="store_true",
                        help="every unit under art/units_seq/")
    parser.add_argument("--apply", action="store_true",
                        help="actually delete (default is dry-run)")
    parser.add_argument("--skip", default="",
                        help="comma-separated categories to keep: "
                             "bad, legacy, cells, logs")
    args = parser.parse_args()

    skip = {s.strip() for s in args.skip.split(",") if s.strip()}
    valid_skip = {"bad", "legacy", "cells", "logs"}
    bad_skip = skip - valid_skip
    if bad_skip:
        sys.stderr.write(f"Unknown --skip categories: {bad_skip}\n"
                         f"Valid: {sorted(valid_skip)}\n")
        sys.exit(2)

    if args.unit:
        # Find the unit dir
        candidates = list(SEQ_ROOT.glob(f"*/{args.unit}"))
        if not candidates:
            sys.stderr.write(f"No unit dir found for {args.unit} under "
                             f"{SEQ_ROOT}\n")
            sys.exit(1)
        units = candidates
    elif args.all:
        units = discover_unit_dirs()
        if not units:
            print(f"No units found under {SEQ_ROOT}")
            return
    else:
        sys.stderr.write("Specify --unit <id> or --all\n")
        sys.exit(2)

    grand_deleted = 0
    grand_bytes = 0
    for u in units:
        result = clean_unit(u, skip, args.apply)
        grand_deleted += result.get("deleted", 0)
        grand_bytes += result.get("bytes", 0)

    print()
    if args.apply:
        print(f"=== TOTAL: deleted {grand_deleted} files, "
              f"freed {fmt_bytes(grand_bytes)} ===")
    else:
        print(f"=== TOTAL (dry-run): would delete {grand_bytes} bytes "
              f"({fmt_bytes(grand_bytes)}) — re-run with --apply ===")


if __name__ == "__main__":
    main()
