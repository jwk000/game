#!/usr/bin/env python3
"""v0.0.8 — Visual sanity-check sheet for AI-generated direction frames.

Builds a grid PNG that lays out one column per stored direction
(SE/NE/SW/NW) and one row per (action, frame_idx). This is the fastest way
to eyeball "is the squire actually facing back-left in the NW shots?"
without booting the Godot preview.

Usage:
    tools/art/inspect_directions.py --unit h1_squire
    tools/art/inspect_directions.py --unit h1_squire --action walk

Output:
    art/units_seq/human/{unit_id}/_logs/directions_{action_or_all}.png

Each cell is the trimmed (NOT cell-fitted) raw PNG, scaled down to a
manageable thumbnail height. Filenames are written underneath each cell.
A red question-mark frame indicates the file is missing.

Why a separate tool from gen_unit_sequence_atlas.py? You'll run this
many times — once after every regen — and we don't want it to need any
of the AI / imagemagick deps just to look at images.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError:
    sys.stderr.write("ERROR: Pillow not installed (`pip install pillow`)\n")
    sys.exit(2)

REPO = Path(__file__).resolve().parents[2]
SEQ_ROOT = REPO / "art/units_seq"

# v0.0.8: only SE + NE are AI-authored; SW/NW are runtime-mirrored from them
# (see tools/art/gen_unit_sequence_atlas.py for the rationale). The sheet
# now lays out 2 columns of authored art instead of 4.
DIRS = ["se", "ne"]
DIR_LABEL = {
    "se": "SE  (front-right ↘) — runtime mirrors → SW",
    "ne": "NE  (back-right ↗) — runtime mirrors → NW",
}

ACTIONS = ["idle", "walk", "attack", "death"]
FRAMES_PER_ACTION = {"idle": 1, "walk": 6, "attack": 6, "death": 4}

THUMB_H = 192      # thumb size in the sheet (height; width keeps aspect)
PADDING = 12
HEADER_H = 48
FOOTER_H = 24
COL_W = 280        # per-direction column width target (wider since only 2 cols now)

BG = (32, 36, 44, 255)
HEADER_BG = (62, 80, 110, 255)
HEADER_FG = (255, 255, 255, 255)
ROW_LABEL_W = 120
ROW_LABEL_BG = (44, 52, 68, 255)
MISSING_BG = (90, 30, 30, 255)
TEXT_FG = (220, 220, 220, 255)


def load_font(size: int):
    # Try a few common paths; fall back to Pillow default if none found.
    for p in [
        "/System/Library/Fonts/Supplemental/Arial.ttf",       # macOS
        "/System/Library/Fonts/Helvetica.ttc",                # macOS
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",    # Linux
        "/Library/Fonts/Arial.ttf",
    ]:
        if Path(p).exists():
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def make_sheet(unit_id: str, action_filter: str | None) -> Path:
    raw_dir = SEQ_ROOT / "human" / unit_id / "_raw"
    log_dir = SEQ_ROOT / "human" / unit_id / "_logs"
    log_dir.mkdir(parents=True, exist_ok=True)

    actions = [action_filter] if action_filter else ACTIONS

    # Build the row list: each row is (action, frame_idx). For idle that's
    # just (idle, 0); for walk frames 0..5; etc.
    rows: list[tuple[str, int]] = []
    for action in actions:
        for i in range(FRAMES_PER_ACTION[action]):
            rows.append((action, i))

    n_rows = len(rows)
    n_cols = len(DIRS)
    cell_w = COL_W
    cell_h = THUMB_H + 36   # space under thumb for filename
    total_w = ROW_LABEL_W + n_cols * cell_w + (n_cols + 2) * PADDING
    total_h = HEADER_H + n_rows * cell_h + (n_rows + 1) * PADDING + FOOTER_H

    sheet = Image.new("RGBA", (total_w, total_h), BG)
    draw = ImageDraw.Draw(sheet)

    title_font = load_font(22)
    header_font = load_font(16)
    label_font = load_font(14)
    fname_font = load_font(11)

    # Title
    draw.rectangle([0, 0, total_w, HEADER_H], fill=HEADER_BG)
    title = "%s  —  direction sanity sheet%s" % (
        unit_id,
        f"  ({action_filter} only)" if action_filter else "")
    draw.text((PADDING, 12), title, font=title_font, fill=HEADER_FG)

    # Column headers
    y = HEADER_H + PADDING - 4
    draw.text((PADDING, y), "frame", font=header_font, fill=HEADER_FG)
    for ci, d in enumerate(DIRS):
        x = ROW_LABEL_W + PADDING + ci * (cell_w + PADDING)
        draw.text((x + 4, y), DIR_LABEL[d], font=header_font, fill=HEADER_FG)

    # Rows
    for ri, (action, frame_idx) in enumerate(rows):
        cy = HEADER_H + PADDING + ri * (cell_h + PADDING) + 18
        # Row label (action_idx)
        label = f"{action}_{frame_idx}"
        draw.rectangle(
            [0, cy - 4, ROW_LABEL_W, cy + cell_h - 8], fill=ROW_LABEL_BG)
        draw.text((PADDING, cy + cell_h // 2 - 12), label,
                  font=label_font, fill=TEXT_FG)

        for ci, d in enumerate(DIRS):
            x = ROW_LABEL_W + PADDING + ci * (cell_w + PADDING)
            cell_rect = (x, cy - 4, x + cell_w, cy + cell_h - 8)
            fname = f"{action}_{d}_{frame_idx}.png"
            fpath = raw_dir / fname
            if not fpath.exists():
                draw.rectangle(cell_rect, fill=MISSING_BG)
                draw.text((x + cell_w // 2 - 8, cy + THUMB_H // 2),
                          "MISSING", font=label_font, fill=(255, 200, 200))
                continue
            try:
                im = Image.open(fpath).convert("RGB")
                # Scale to thumb height while keeping aspect, then center
                w, h = im.size
                scale = THUMB_H / h
                new_w = int(round(w * scale))
                new_h = THUMB_H
                # Don't blow tiny images up beyond their real size
                if new_w > cell_w - 8:
                    s2 = (cell_w - 8) / new_w
                    new_w = int(round(new_w * s2))
                    new_h = int(round(new_h * s2))
                im_thumb = im.resize((new_w, new_h), Image.LANCZOS)
                paste_x = x + (cell_w - new_w) // 2
                paste_y = cy + (THUMB_H - new_h) // 2
                sheet.paste(im_thumb, (paste_x, paste_y))
                # Caption with filename
                draw.text((x + 4, cy + THUMB_H + 4), fname,
                          font=fname_font, fill=TEXT_FG)
            except Exception as exc:
                draw.rectangle(cell_rect, fill=MISSING_BG)
                draw.text((x + 4, cy + 8), f"err: {exc}",
                          font=label_font, fill=(255, 200, 200))

    # Footer hint
    hint = ("Each ROW is the same animation frame; each COLUMN is a "
            "different stored direction. Verify at a glance: SE faces "
            "front-right, NE faces back-right (away from camera), SW = "
            "front-left, NW = back-left.  Game runtime mirrors SW/NW from "
            "SE/NE for cost; this sheet shows the raw AI-authored frames.")
    fy = total_h - FOOTER_H
    draw.rectangle([0, fy, total_w, total_h], fill=(20, 22, 28, 255))
    draw.text((PADDING, fy + 4), hint, font=label_font, fill=(180, 180, 200))

    out_name = (f"directions_{action_filter}.png"
                if action_filter else "directions_all.png")
    out_path = log_dir / out_name
    sheet.save(out_path, "PNG")
    return out_path


def main():
    parser = argparse.ArgumentParser(description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--unit", required=True,
                        help="unit id, e.g. h1_squire")
    parser.add_argument("--action", choices=ACTIONS,
                        help="restrict sheet to one action (default: all)")
    args = parser.parse_args()

    path = make_sheet(args.unit, args.action)
    print(f"Wrote: {path}")


if __name__ == "__main__":
    main()
