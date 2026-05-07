#!/usr/bin/env python3
"""
v0.0.7 — Grid-layout atlas pipeline for non-humanoid skeletal rigs.

The humanoid pipeline (`atlas_infer.py`) does a free-form disassembly:
Gemini renders 12 floating limbs, flood-fill finds them, spatial
heuristics classify them. That works because the humanoid skeleton
has strong spatial priors (head top, legs bottom, torso centre).

Non-humanoid rigs (catapult chassis, gryphon wings, ...) have NO
shared layout convention, so rather than write a new heuristic per
rig we fix the layout: the operator chooses an N-column M-row grid
(typically 2x3 for catapult, 3x3 for gryphon), each cell fixed-size,
and the prompt instructs Gemini to draw exactly ONE bone in each
cell, in a fixed reading order. The bone order is supplied at
generation time (a list aligned with the rig.json bones).

Output is the same triple as humanoid:
  - atlas.png       (1024x1024 white-bg JPEG-as-PNG from Gemini)
  - atlas_rgba.png  (transparent via keyout_white.py)
  - atlas.json      ({bbox, pivot, joint_to_parent, z} per bone)
  - atlas_overlay.png (debug)

Usage:
    python3 tools/art/atlas_grid.py \
        --image art/units_skeletal/human/h6_catapult/atlas.png \
        --rig data/rigs/h6_catapult.json \
        --bone-order base_chassis,wheels,weight_box,arm_throw,banner \
        --grid 3x2 \
        --out-json art/units_skeletal/human/h6_catapult/atlas.json \
        --rgba-out art/units_skeletal/human/h6_catapult/atlas_rgba.png \
        --debug-overlay art/units_skeletal/human/h6_catapult/atlas_overlay.png

The grid is read row-major: cell (0,0) = top-left = first bone in
--bone-order; cell (col, row) = row * ncols + col.

Per-bone bbox is computed by running flood-fill INSIDE each grid
cell (with a small margin so the AI can have the part not perfectly
centred), then taking the largest connected component as the bone's
silhouette. This recovers tight pixel-precise bboxes even though
the prompt only constrained which CELL the part lives in.
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import deque
from pathlib import Path
from typing import Dict, List, Optional, Tuple

from PIL import Image, ImageDraw, ImageFont


def find_largest_component_in_rect(
    img: Image.Image,
    rect: Tuple[int, int, int, int],
    bg_threshold: int = 240,
    min_component_px: int = 200,
) -> Optional[Tuple[int, int, int, int]]:
    """Flood-fill scan restricted to `rect = (x, y, w, h)`. Returns
    the bbox of the LARGEST connected subject component inside the
    rect, or None if no component meets the size threshold.

    Implementation: mirrors atlas_infer.find_components but bounded
    to the cell so we never spill into adjacent cells (cells are
    drawn with a 24px gutter so this should hold even if Gemini
    ignores the gutter slightly — the inner search rect adds a
    small inward margin too).
    """
    rx, ry, rw, rh = rect
    if img.mode != "RGB":
        img = img.convert("RGB")
    px = img.load()
    visited = {}

    def is_subject(x: int, y: int) -> bool:
        r, g, b = px[x, y]
        return min(r, g, b) < bg_threshold

    best: Optional[Tuple[int, int, int, int]] = None
    best_area: int = 0

    for y0 in range(ry, ry + rh):
        for x0 in range(rx, rx + rw):
            if (x0, y0) in visited:
                continue
            if not is_subject(x0, y0):
                visited[(x0, y0)] = True
                continue
            min_x, min_y, max_x, max_y = x0, y0, x0, y0
            count = 0
            q = deque([(x0, y0)])
            visited[(x0, y0)] = True
            while q:
                x, y = q.popleft()
                count += 1
                if x < min_x: min_x = x
                if y < min_y: min_y = y
                if x > max_x: max_x = x
                if y > max_y: max_y = y
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    nx, ny = x + dx, y + dy
                    if rx <= nx < rx + rw and ry <= ny < ry + rh:
                        if (nx, ny) in visited:
                            continue
                        visited[(nx, ny)] = True
                        if is_subject(nx, ny):
                            q.append((nx, ny))
            if count >= min_component_px:
                area = (max_x - min_x + 1) * (max_y - min_y + 1)
                if area > best_area:
                    best_area = area
                    best = (min_x, min_y,
                            max_x - min_x + 1, max_y - min_y + 1)
    return best


def default_pivot(bone: str, w: int, h: int) -> Tuple[int, int]:
    """Pick a sensible bbox-relative pivot for a bone by name. The
    operator should hand-tweak in atlas.json afterward — this is just
    the first draft. Heuristics by suffix / role:

      - root bones (no '_*' suffix, treated as torso/body): centre
      - banner / pole-like things: bottom-centre (rotates around base)
      - wheels: centre (rotates in place)
      - arm_throw / wing_*: rotates from one end — pick "anchor end"
        (we'd love to know which end, but defaulting to top works
        for arms hanging down and bottom-anchor poles)
      - weapon_*: bottom-centre (grip)
      - rider_*: centre
    """
    cx = w // 2
    if bone == "weapon" or bone.startswith("weapon_"):
        return (cx, h - max(4, h // 8))
    if bone == "banner":
        return (cx, h - max(4, h // 8))
    if bone == "wheels":
        return (cx, h // 2)
    if bone == "arm_throw":
        return (cx, h - max(4, h // 8))   # rotate around the base mounted on chassis
    if bone == "weight_box":
        return (cx, max(4, h // 8))       # hangs from a hinge near the top
    if bone.startswith("wing_"):
        return (cx, max(4, h // 4))       # wings flap from the shoulder root
    if bone.startswith("rider_arm"):
        return (cx, max(4, h // 8))       # shoulder
    if bone.startswith("rider_"):
        return (cx, h // 2)
    if bone == "mount_body" or bone == "base_chassis":
        return (cx, h // 2)
    return (cx, h // 2)


def write_overlay(
    atlas_path: Path,
    parts: Dict[str, Dict],
    out_path: Path,
) -> None:
    img = Image.open(atlas_path).convert("RGBA")
    draw = ImageDraw.Draw(img)
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 16)
    except OSError:
        font = ImageFont.load_default()
    for bone, p in parts.items():
        x, y, w, h = p["bbox"]
        px, py = p["pivot"]
        draw.rectangle([x, y, x + w - 1, y + h - 1],
                       outline=(0, 200, 0, 255), width=2)
        cx, cy = x + px, y + py
        draw.line([cx - 6, cy, cx + 6, cy], fill=(220, 0, 0, 255), width=2)
        draw.line([cx, cy - 6, cx, cy + 6], fill=(220, 0, 0, 255), width=2)
        draw.text((x, max(0, y - 18)), bone, fill=(0, 0, 0, 255), font=font)
    img.save(out_path, "PNG")


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    ap.add_argument("--image", type=Path, required=True,
                    help="Source 1024x1024 white-bg atlas PNG.")
    ap.add_argument("--rig", type=Path, required=True,
                    help="Path to the rig.json describing bones.")
    ap.add_argument("--bone-order", type=str, required=True,
                    help="Comma-separated bone names in row-major grid "
                         "order. Length MUST match grid ncols * nrows.")
    ap.add_argument("--grid", type=str, required=True,
                    help="Grid dimensions, e.g. '3x2' = 3 cols x 2 rows.")
    ap.add_argument("--out-json", type=Path, required=True)
    ap.add_argument("--rgba-out", type=Path, default=None)
    ap.add_argument("--debug-overlay", type=Path, default=None)
    ap.add_argument("--bg-threshold", type=int, default=240)
    ap.add_argument("--min-component-px", type=int, default=200)
    ap.add_argument("--cell-margin-px", type=int, default=8,
                    help="Inward margin when searching each cell, so a "
                         "part that bleeds slightly into the gutter is "
                         "still found (atlas prompt mandates a 24px "
                         "gutter so 8px inward margin still leaves us "
                         "16px of safety inside the cell).")
    args = ap.parse_args()

    if not args.image.exists():
        print(f"ERROR: image not found: {args.image}", file=sys.stderr)
        return 1
    if not args.rig.exists():
        print(f"ERROR: rig.json not found: {args.rig}", file=sys.stderr)
        return 1

    # Parse grid + bone order.
    try:
        ncols_str, nrows_str = args.grid.lower().split("x")
        ncols, nrows = int(ncols_str), int(nrows_str)
    except (ValueError, AttributeError):
        print(f"ERROR: invalid --grid '{args.grid}'; expected like '3x2'",
              file=sys.stderr)
        return 1
    bones = [b.strip() for b in args.bone_order.split(",") if b.strip()]
    if len(bones) > ncols * nrows:
        print(f"ERROR: --bone-order has {len(bones)} bones but grid "
              f"holds only {ncols * nrows} cells",
              file=sys.stderr)
        return 1

    rig_data = json.loads(args.rig.read_text())
    rig_bones = rig_data.get("bones", {})
    bone_z = {name: int(b.get("z", 0)) for name, b in rig_bones.items()}
    bone_parent = {name: b.get("parent", None) for name, b in rig_bones.items()}

    # Validate every requested bone exists in rig (sentinels exempt).
    for b in bones:
        if b == "_skip" or b == "":
            continue
        if b not in rig_bones:
            print(f"ERROR: bone '{b}' not declared in rig.json bones",
                  file=sys.stderr)
            return 1

    img = Image.open(args.image).convert("RGB")
    W, H = img.size
    cell_w = W // ncols
    cell_h = H // nrows
    print(f"[atlas_grid] image={W}x{H} grid={ncols}x{nrows} cell={cell_w}x{cell_h}")

    # Detect & erase Gemini's grid lines. Strategy: a grid LINE is a
    # row (or column) of dark pixels where the dark stretch is BOTH
    # very long (>50% of image dimension) AND horizontally / vertically
    # contiguous (a single thin stripe, not a chunky part).
    #
    # We compute:
    #   - For each row y, the LONGEST contiguous run of non-white
    #     pixels. If that run >= 50% of W, the row is "line-like".
    #   - Same for columns.
    # We then check that line-like rows form a CLUSTER (e.g. 1-5
    # consecutive y values), not a tall block (>20 rows = it's
    # probably a part's silhouette). Erase only the qualifying
    # cluster rows / columns.
    px = img.load()
    threshold = args.bg_threshold

    def long_run(values: List[bool]) -> int:
        best = 0
        cur = 0
        for v in values:
            if v:
                cur += 1
                if cur > best:
                    best = cur
            else:
                cur = 0
        return best

    line_y: List[int] = []
    for y in range(H):
        row = []
        for x in range(W):
            r, g, b = px[x, y]
            row.append(min(r, g, b) < threshold)
        if long_run(row) >= int(W * 0.50):
            line_y.append(y)
    line_x: List[int] = []
    for x in range(W):
        col = []
        for y in range(H):
            r, g, b = px[x, y]
            col.append(min(r, g, b) < threshold)
        if long_run(col) >= int(H * 0.50):
            line_x.append(x)

    # Cluster consecutive line rows/cols and only keep clusters whose
    # thickness <= 6 pixels (true grid lines are 1–4 px thick;
    # part silhouettes that span >50% of the image rarely have so
    # thin a top/bottom edge profile because the silhouette is
    # convex from one side to the other).
    def thin_clusters(idxs: List[int], max_thickness: int = 6) -> List[int]:
        if not idxs:
            return []
        out: List[int] = []
        cluster = [idxs[0]]
        for i in idxs[1:]:
            if i - cluster[-1] <= 2:
                cluster.append(i)
            else:
                if len(cluster) <= max_thickness:
                    out.extend(cluster)
                cluster = [i]
        if len(cluster) <= max_thickness:
            out.extend(cluster)
        return out

    line_y = thin_clusters(line_y)
    line_x = thin_clusters(line_x)
    if line_y or line_x:
        print(f"[atlas_grid] erasing {len(line_y)} grid rows + "
              f"{len(line_x)} grid cols (thin-line filtered)")
    for y in line_y:
        for x in range(W):
            px[x, y] = (255, 255, 255)
    for x in line_x:
        for y in range(H):
            px[x, y] = (255, 255, 255)

    # Strategy: use whole-image flood-fill (atlas_infer style) and
    # let parts land where they will. Then ASSIGN each found component
    # to a bone_order entry by mapping its centre point back to a grid
    # cell — this absorbs Gemini's small placement drift without
    # requiring strict cell discipline.
    #
    # Why not stay strictly cell-bounded? Earlier versions of this
    # tool flood-filled inside each cell with an inward margin. That
    # broke when Gemini drew its OWN inner grid lines (~RGB 5–100
    # depending on cell): no threshold could erase them without also
    # eating black part outlines, and erasing along x = col*cell_w
    # missed the inner-cell bisector lines Gemini sometimes adds.
    # Going to whole-image flood-fill makes the dark grid lines a
    # SEPARATE component (one massive cross-shaped silhouette) which
    # we can then drop by min size + non-rectangular heuristics.
    sys.path.insert(0, str(Path(__file__).parent))
    from atlas_infer import find_components  # type: ignore
    bboxes = find_components(
        img, bg_threshold=args.bg_threshold,
        min_component_px=args.min_component_px,
    )
    # Filter out components that look like grid lines: very wide (>=
    # 80% of image width) or very tall (>= 80% of image height) AND
    # ALSO span more than one cell are almost certainly the grid line
    # network rather than a part.
    def looks_like_grid(b: Tuple[int, int, int, int]) -> bool:
        bx, by, bw, bh = b
        if bw >= int(W * 0.85) or bh >= int(H * 0.85):
            return True
        # A component much wider than typical cell + spanning a thin
        # band is also suspicious.
        if bh < 12 and bw > cell_w:
            return True
        if bw < 12 and bh > cell_h:
            return True
        return False
    bboxes = [b for b in bboxes if not looks_like_grid(b)]
    print(f"[atlas_grid] {len(bboxes)} non-grid components after filter")

    # Now assign each component to a bone_order slot by computing
    # its (row, col) cell position from its bbox centre. If two parts
    # land in the same cell, keep the larger one; if a cell has none,
    # log a warning.
    by_cell: Dict[Tuple[int, int], Tuple[int, int, int, int]] = {}
    for b in bboxes:
        bx, by, bw, bh = b
        cx = bx + bw // 2
        cy = by + bh // 2
        col = min(ncols - 1, cx // cell_w)
        row = min(nrows - 1, cy // cell_h)
        prev = by_cell.get((col, row))
        if prev is None or bw * bh > prev[2] * prev[3]:
            by_cell[(col, row)] = b

    parts: Dict[str, Dict] = {}
    for i, bone in enumerate(bones):
        if bone == "" or bone == "_skip":
            continue
        col = i % ncols
        row = i // ncols
        bbox = by_cell.get((col, row))
        if bbox is None:
            print(f"  WARN: no component found for bone '{bone}' "
                  f"in cell ({col},{row})",
                  file=sys.stderr)
            continue
        bx, by, bw, bh = bbox
        ppx, ppy = default_pivot(bone, bw, bh)
        entry: Dict = {"bbox": [bx, by, bw, bh], "pivot": [ppx, ppy],
                       "z": bone_z.get(bone, 0)}
        # joint_to_parent: a sensible default in PARENT-bbox-relative
        # pixels. We use (parent_w/2, parent_h * 3/4) which lands
        # near the lower-centre of the parent — a reasonable
        # attachment for arm-on-chassis, wing-on-body, hammer-on-arm
        # without unit-specific knowledge. Operator can hand-tweak.
        parent = bone_parent.get(bone)
        if parent is not None and parent in parts:
            pb = parts[parent]["bbox"]
            entry["joint_to_parent"] = [pb[2] // 2, pb[3] * 3 // 4]
        parts[bone] = entry
        print(f"  bone {bone:18s} cell=({col},{row}) "
              f"bbox=({bx:4d},{by:4d},{bw:4d},{bh:4d}) z={bone_z.get(bone, 0)}")

    # Write atlas.json.
    image_field = (
        args.rgba_out.name if args.rgba_out
        else args.image.name
    )
    atlas_json = {
        "atlas_id": args.out_json.parent.name + "_v1",
        "image": image_field,
        "image_source": args.image.name,
        "image_size": [W, H],
        "bg_color_keyout": [255, 255, 255],
        "bg_threshold": args.bg_threshold,
        "_doc": (
            "Generated by tools/art/atlas_grid.py for a non-humanoid "
            "rig. Each bone's bbox came from a flood-fill inside its "
            "fixed grid cell; pivots and joint_to_parent are heuristic "
            "first drafts. Operator should validate the overlay PNG "
            "before committing — see units-art-spec.md §3.5.1."
        ),
        "grid": {"ncols": ncols, "nrows": nrows,
                 "bone_order": bones},
        "parts": parts,
    }
    args.out_json.parent.mkdir(parents=True, exist_ok=True)
    args.out_json.write_text(json.dumps(atlas_json, indent=2))
    print(f"[atlas_grid] wrote {args.out_json} "
          f"({len(parts)}/{len(bones)} bones)")

    if args.debug_overlay:
        write_overlay(args.image, parts, args.debug_overlay)
        print(f"[atlas_grid] overlay → {args.debug_overlay}")

    if args.rgba_out:
        sys.path.insert(0, str(Path(__file__).parent))
        from keyout_white import keyout_white  # type: ignore
        # Pre-clean: paint over Gemini's grid-line silhouettes by
        # rendering each part's bbox onto a fresh white canvas. This
        # is the runtime atlas — only the registered parts should be
        # visible after keyout; lines, arrows, accidental annotations
        # are simply dropped. We crop each part from the source image
        # and paste it onto a blank canvas at the same coordinates,
        # leaving the rest of the canvas pure white (and therefore
        # transparent after keyout).
        clean = Image.new("RGB", (W, H), (255, 255, 255))
        src = Image.open(args.image).convert("RGB")
        for entry in parts.values():
            bx, by, bw, bh = entry["bbox"]
            crop = src.crop((bx, by, bx + bw, by + bh))
            clean.paste(crop, (bx, by))
        rgba = keyout_white(
            clean,
            threshold=args.bg_threshold,
            feather=0,
            crop=False,
            padding=0,
        )
        args.rgba_out.parent.mkdir(parents=True, exist_ok=True)
        rgba.save(args.rgba_out, "PNG")
        print(f"[atlas_grid] RGBA atlas → {args.rgba_out}")

    return 0 if len(parts) == len(bones) else 2


if __name__ == "__main__":
    sys.exit(main())
