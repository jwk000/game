#!/usr/bin/env python3
"""
v0.0.6 Phase 3 — Atlas → atlas.json inference pipeline.

Input:  art/units_skeletal/{race}/{unit_id}/atlas.png  (1024x1024 white-bg)
Output: art/units_skeletal/{race}/{unit_id}/atlas.json (bbox + pivot per bone)

Pipeline (3 stages):

  1) CV connected-component analysis (Pillow flood-fill seed scan):
     - threshold pixels: subject = any pixel where min(R,G,B) < bg_threshold
     - flood-fill from each unvisited subject pixel → one component
     - reject tiny components (< MIN_COMPONENT_PX, anti-aliasing pepper noise)
     - reject components touching the image border (signals subject rendered
       outside the safe area; ask the operator to re-generate)
     - return one bbox per component

  2) Vision LLM labelling:
     - for each bbox, crop a small thumbnail with a margin and ask Gemini
       to classify it into one of the 12 humanoid bone keys
     - LLM only reads cropped pixels → reliable labelling, vs. asking it
       to count + locate bboxes which it does poorly
     - tie-breaks: if two crops both classify as 'arm_l_upper', use bbox
       x-position (atlas was generated with a known arrangement)

  3) Pivot heuristic:
     - default pivot = bbox-relative (cx, cy_top_quarter) — i.e. horizontal
       centre, near the top of the bbox where joints typically connect
     - per-bone overrides for special pivots (weapon grip = bottom-centre)
     - operator can hand-tweak in the produced JSON; this is a 'first draft'

Usage:
    python3 tools/art/atlas_infer.py \
        art/units_skeletal/human/h1_squire/atlas.png \
        art/units_skeletal/human/h1_squire/atlas.json \
        [--bg-threshold 240] \
        [--min-component-px 200] \
        [--debug-overlay /tmp/atlas_overlay.png]

The --debug-overlay flag draws each bbox + label on top of the atlas
and saves it; that's the manual-validation step from spec §3.5.1 (4).

Why a script and not raw LLM call?
- Pixel-precise bboxes from CV (single-pixel accuracy) vs. LLM-reported
  coordinates (±20 px error). For a 1024px atlas, ±20 px ruins joint
  alignment. LLM's strength is *labelling cropped images*, which we use.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import tempfile
from collections import deque
from pathlib import Path
from typing import Dict, List, Tuple

from PIL import Image, ImageDraw, ImageFont


# 12 bone keys in canonical order. atlas_infer outputs entries in this order
# so atlas.json reads top-to-bottom in the same hierarchy as rig.json.
BONE_KEYS = [
    "head",
    "torso_upper",
    "pelvis",
    "arm_l_upper",
    "arm_l_fore",
    "arm_r_upper",
    "arm_r_fore",
    "leg_l_upper",
    "leg_l_lower",
    "leg_r_upper",
    "leg_r_lower",
    "weapon",
]

# Per-bone z-index defaults from spec §3.1 (z=+1 viewer-far / z=-1 viewer-near).
# These are written into atlas.json for reference / debug only — at runtime
# SkeletalUnitRig reads z FROM rig.json (single source of truth for layering),
# not from atlas.json. Keep them aligned with rig.json for human consumers
# of atlas.json (e.g. operators tweaking pivots in the dev overlay).
BONE_Z = {
    # Phase-3 z-stack revision (2026-05-07): all non-negative, with a wider
    # spread so far-side limbs render behind the torso and near-side limbs
    # render in front. See data/rigs/human_v2.json bone docs for the full
    # rationale and required ordering.
    "leg_l_upper": 1,
    "leg_l_lower": 2,
    "arm_l_upper": 2,
    "arm_l_fore": 2,
    "pelvis": 3,
    "torso_upper": 4,
    "leg_r_upper": 5,
    "leg_r_lower": 5,
    "arm_r_upper": 6,
    "arm_r_fore": 6,
    "head": 7,
    "weapon": 8,
}

# Bone parent → used when emitting joint_to_parent default.
BONE_PARENT = {
    "head": "torso_upper",
    "torso_upper": None,
    "pelvis": "torso_upper",
    "arm_l_upper": "torso_upper",
    "arm_l_fore": "arm_l_upper",
    "arm_r_upper": "torso_upper",
    "arm_r_fore": "arm_r_upper",
    "leg_l_upper": "pelvis",
    "leg_l_lower": "leg_l_upper",
    "leg_r_upper": "pelvis",
    "leg_r_lower": "leg_r_upper",
    "weapon": "arm_r_fore",
}


def default_joint_in_parent(
    bone: str,
    parent_bbox: Tuple[int, int, int, int],
) -> Tuple[int, int]:
    """Return the default attachment point IN the parent's sprite local
    pixel coordinates (i.e. relative to parent bbox top-left).

    These values come from human-anatomy convention applied to the spec
    §3.1 hierarchy:
      - head → torso_upper: top-centre of torso (neck)
      - pelvis → torso_upper: bottom-centre of torso
      - arm_*_upper → torso_upper: top sides of torso (shoulders)
      - arm_*_fore → arm_*_upper: bottom of upper arm (elbow)
      - leg_*_upper → pelvis: bottom sides of pelvis (hips)
      - leg_*_lower → leg_*_upper: bottom of thigh (knee)
      - weapon → arm_r_fore: tip of forearm (hand)

    All values are bbox-relative pixels, so they automatically scale with
    the parent bbox dimensions of any unit. Operator hand-tweaks expected.
    """
    pw, ph = parent_bbox[2], parent_bbox[3]
    cx = pw // 2
    if bone == "head":
        return (cx, 4)                        # neck: top of torso
    if bone == "pelvis":
        return (cx, ph - 4)                   # bottom of torso
    if bone == "arm_l_upper":
        return (pw - max(8, pw // 8), ph // 5)  # right side of torso (atlas-right = char-left)
    if bone == "arm_r_upper":
        return (max(8, pw // 8), ph // 5)     # left side of torso
    if bone == "leg_l_upper":
        return (pw - max(8, pw // 4), ph - 4) # right side of pelvis
    if bone == "leg_r_upper":
        return (max(8, pw // 4), ph - 4)      # left side of pelvis
    if bone.endswith("_fore"):
        return (cx, ph - 4)                   # elbow: bottom of upper arm
    if bone.endswith("_lower"):
        return (cx, ph - 4)                   # knee: bottom of thigh
    if bone == "weapon":
        # The weapon attaches at the rendered HAND of arm_r_fore.
        # The forearm sprite is drawn elbow-at-top, hand-at-bottom,
        # so the hand lives at roughly bbox-bottom-centre, with a
        # tiny inset for the wrist (~5% from bottom). Earlier
        # attempts used ph - ph/8 which sat the hand 12% up from the
        # bottom — too high, leaving the weapon dangling below the
        # palm.
        return (cx, int(ph * 0.95))
    return (cx, ph // 2)


def find_components(
    img: Image.Image,
    bg_threshold: int = 240,
    min_component_px: int = 200,
) -> List[Tuple[int, int, int, int]]:
    """Flood-fill scan: return list of bboxes (x,y,w,h), one per component.

    Implementation note: BFS with manual visited mask (avoids Pillow's
    ImageDraw.floodfill which mutates the image). Pure Python is fast
    enough at 1024x1024 (~1M pixels in <1s on M-class Macs).
    """
    if img.mode != "RGB":
        img = img.convert("RGB")
    W, H = img.size
    px = img.load()
    visited = bytearray(W * H)  # 0 = unseen, 1 = part of bg/processed
    bboxes: List[Tuple[int, int, int, int]] = []

    def is_subject(x: int, y: int) -> bool:
        r, g, b = px[x, y]
        # min(R,G,B) < threshold → at least one channel is "darker than
        # white", so the pixel belongs to a subject silhouette. Using min
        # instead of avg correctly handles bright reds / blues that have
        # one low channel.
        return min(r, g, b) < bg_threshold

    for y0 in range(H):
        for x0 in range(W):
            idx0 = y0 * W + x0
            if visited[idx0]:
                continue
            if not is_subject(x0, y0):
                visited[idx0] = 1
                continue
            # BFS the component
            min_x, min_y, max_x, max_y = x0, y0, x0, y0
            count = 0
            q = deque([(x0, y0)])
            visited[idx0] = 1
            while q:
                x, y = q.popleft()
                count += 1
                if x < min_x:
                    min_x = x
                if y < min_y:
                    min_y = y
                if x > max_x:
                    max_x = x
                if y > max_y:
                    max_y = y
                # 4-connected neighbours; 8-connected would merge components
                # whose silhouettes touch only at corners, which we want
                # *separate* (e.g. arm + forearm with diagonal AA pixels).
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < W and 0 <= ny < H:
                        nidx = ny * W + nx
                        if not visited[nidx]:
                            if is_subject(nx, ny):
                                visited[nidx] = 1
                                q.append((nx, ny))
                            else:
                                visited[nidx] = 1
            if count >= min_component_px:
                bboxes.append((
                    min_x, min_y,
                    max_x - min_x + 1, max_y - min_y + 1,
                ))
    return bboxes


def label_bbox_with_llm(
    atlas_path: Path,
    bbox: Tuple[int, int, int, int],
    candidates: List[str],
) -> str:
    """Crop the bbox with a 16px margin, ask Gemini to classify into one
    of the candidate bone keys. Returns the chosen key or the empty string
    if classification failed / no good match.

    NOTE: empirically Gemini frequently confuses arms vs legs and L vs R
    when given 12-way classification. Use `label_bbox_coarse_with_llm`
    instead for a 6-way coarse classification + spatial post-processing.
    """
    x, y, w, h = bbox
    margin = 16
    img = Image.open(atlas_path).convert("RGBA")
    W, H = img.size
    cx0 = max(0, x - margin)
    cy0 = max(0, y - margin)
    cx1 = min(W, x + w + margin)
    cy1 = min(H, y + h + margin)
    crop = img.crop((cx0, cy0, cx1, cy1))

    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as f:
        crop.save(f.name, "PNG")
        crop_path = f.name
    try:
        prompt = (
            "This is a small cropped image showing ONE body part of a "
            "humanoid game character (a knight in armor). Classify it into "
            "exactly one of these labels:\n"
            + "\n".join(f"  - {c}" for c in candidates)
            + "\n\nRules:\n"
            + "- 'head' = anything with a face or helmet visible.\n"
            + "- 'torso_upper' = chest plate / breastplate (no face, no legs).\n"
            + "- 'pelvis' = waist sash or belt area only.\n"
            + "- 'arm_*_upper' = shoulder to elbow, no hand visible.\n"
            + "- 'arm_*_fore' = forearm with hand/glove, no shoulder.\n"
            + "- 'leg_*_upper' = thigh, no boot.\n"
            + "- 'leg_*_lower' = boot / lower leg.\n"
            + "- 'weapon' = sword / blade / weapon, no body part.\n"
            + "- Left vs right: assume the character faces lower-right; "
            "if the part is on the right side of the original sprite sheet, "
            "it's the character's *left* (their left = our right when they "
            "face us). When unsure, pick whichever has not been used yet "
            "in alphabetical order.\n\n"
            "Respond with ONLY the label (no explanation, no punctuation), "
            "exactly one of the candidates above."
        )
        result = subprocess.run(
            ["animal-mediakit", "analyze", crop_path, "--prompt", prompt],
            capture_output=True, text=True, timeout=60,
        )
        out = (result.stdout or "").strip()
        # Find which candidate appears in the LLM response. We don't trust
        # exact equality — LLMs sometimes append punctuation. Take the
        # first candidate that appears in the output (case-insensitive).
        out_lower = out.lower()
        for c in candidates:
            if c in out_lower:
                return c
        return ""
    finally:
        try:
            os.unlink(crop_path)
        except OSError:
            pass


## Coarse classes the LLM picks from. Empirically Gemini's accuracy
## drops sharply past ~6 classes; with the same model going from 12-way
## to 6-way fixed the L/R + arm-vs-leg confusion in tests.
COARSE_CLASSES = ["head", "torso", "pelvis", "arm", "leg", "weapon"]


def label_bbox_coarse_with_llm(
    atlas_path: Path,
    bbox: Tuple[int, int, int, int],
) -> str:
    """6-way coarse classification: head / torso / pelvis / arm / leg /
    weapon. We resolve upper-vs-lower and left-vs-right purely from
    bbox spatial layout afterwards (see `assign_fine_labels`).
    """
    x, y, w, h = bbox
    margin = 16
    img = Image.open(atlas_path).convert("RGBA")
    W, H = img.size
    cx0 = max(0, x - margin)
    cy0 = max(0, y - margin)
    cx1 = min(W, x + w + margin)
    cy1 = min(H, y + h + margin)
    crop = img.crop((cx0, cy0, cx1, cy1))

    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as f:
        crop.save(f.name, "PNG")
        crop_path = f.name
    try:
        prompt = (
            "This crop shows ONE body part of an armoured knight. "
            "Classify it into EXACTLY ONE of these 6 categories:\n"
            "  - head    (helmet, face)\n"
            "  - torso   (chest plate, breastplate)\n"
            "  - pelvis  (waist sash, belt area, no torso, no legs)\n"
            "  - arm     (an arm segment with shoulder pad / armor / "
            "or gauntlet hand — anything for the upper limbs)\n"
            "  - leg     (a leg segment with thigh / boot — anything "
            "for the lower limbs)\n"
            "  - weapon  (sword, blade)\n"
            "\n"
            "Rules:\n"
            "  - 'arm' includes both upper arm AND forearm AND hand.\n"
            "  - 'leg' includes both thigh AND shin AND boot.\n"
            "  - Do NOT distinguish left vs right; just say 'arm' or 'leg'.\n"
            "\n"
            "Reply with EXACTLY one word from the list above. No "
            "explanation, no punctuation."
        )
        result = subprocess.run(
            ["animal-mediakit", "analyze", crop_path, "--prompt", prompt],
            capture_output=True, text=True, timeout=60,
        )
        out = (result.stdout or "").strip().lower()
        for c in COARSE_CLASSES:
            if c in out:
                return c
        return ""
    finally:
        try:
            os.unlink(crop_path)
        except OSError:
            pass


def assign_fine_labels(
    bboxes: List[Tuple[int, int, int, int]],
    coarse: List[str],
) -> List[str]:
    """Convert 6-class coarse labels into 12 fine bone keys using
    spatial layout.

    Strategy:
      - Singletons (head, torso, pelvis, weapon): pick the largest such
        bbox if multiple, else use as-is.
      - Arms (4 expected: 2 uppers + 2 fores):
          * sort by y → top half = uppers, bottom half = fores
          * within each half: smaller x → arm_r (char-right), larger x → arm_l
      - Legs (4 expected: 2 uppers + 2 lowers):
          * sort by y → top half = uppers (thighs), bottom half = lowers (shins)
          * within each half: smaller x → leg_r, larger x → leg_l
    """
    n = len(bboxes)
    # Group indices by coarse class.
    groups: Dict[str, List[int]] = {c: [] for c in COARSE_CLASSES}
    for i, c in enumerate(coarse):
        if c:
            groups.setdefault(c, []).append(i)

    out = [""] * n

    # Singletons — for each, pick the bbox with largest area if >1.
    for cls in ("head", "torso", "pelvis", "weapon"):
        idxs = groups.get(cls, [])
        if not idxs:
            continue
        if len(idxs) > 1:
            idxs = sorted(
                idxs,
                key=lambda i: -bboxes[i][2] * bboxes[i][3],  # largest first
            )
        chosen = idxs[0]
        if cls == "torso":
            out[chosen] = "torso_upper"
        else:
            out[chosen] = cls

    def split_pair_by_y(idxs: List[int]) -> Tuple[List[int], List[int]]:
        """Sort by y-centre and split into top half / bottom half."""
        idxs = sorted(idxs, key=lambda i: bboxes[i][1] + bboxes[i][3] / 2)
        mid = len(idxs) // 2
        return idxs[:mid], idxs[mid:]

    def assign_lr_pair(
        top_idxs: List[int],
        suffix_top: str,
        suffix_bot: str,
        prefix: str,
    ) -> None:
        """Assign 2 indices in top_idxs and bot_idxs to {prefix}_r_{suffix}
        and {prefix}_l_{suffix} based on x-position.
        """
        for grp, suffix in ((top_idxs[0], suffix_top), (top_idxs[1], suffix_bot)):
            pass  # placeholder: see real logic below

    # Arms: 4 expected.
    arm_idxs = groups.get("arm", [])
    if len(arm_idxs) == 4:
        top, bot = split_pair_by_y(arm_idxs)
        # Top pair = upper arms; bottom pair = forearms.
        for pair, suffix in ((top, "upper"), (bot, "fore")):
            pair_sorted = sorted(pair, key=lambda i: bboxes[i][0])
            # smaller x = atlas-left = char-right
            out[pair_sorted[0]] = f"arm_r_{suffix}"
            out[pair_sorted[1]] = f"arm_l_{suffix}"
    else:
        print(
            f"WARN: expected 4 'arm' bboxes, got {len(arm_idxs)}. "
            "Spatial assignment skipped — bones will be missing.",
            file=sys.stderr,
        )

    # Legs: 4 expected.
    leg_idxs = groups.get("leg", [])
    if len(leg_idxs) == 4:
        top, bot = split_pair_by_y(leg_idxs)
        for pair, suffix in ((top, "upper"), (bot, "lower")):
            pair_sorted = sorted(pair, key=lambda i: bboxes[i][0])
            out[pair_sorted[0]] = f"leg_r_{suffix}"
            out[pair_sorted[1]] = f"leg_l_{suffix}"
    else:
        print(
            f"WARN: expected 4 'leg' bboxes, got {len(leg_idxs)}. "
            "Spatial assignment skipped — bones will be missing.",
            file=sys.stderr,
        )

    return out


def assign_spatial_labels(
    bboxes: List[Tuple[int, int, int, int]],
    image_size: Tuple[int, int],
) -> List[str]:
    """Pure-geometry classification of 12 bboxes using the atlas layout
    constraints declared in our prompt:

      - head:    smallest-y bbox (topmost)
      - weapon:  largest aspect-ratio (h/w) bbox AND on the far side x
      - torso_upper: largest area among bboxes whose y-centre is in the
                     mid-upper band (after excluding head)
      - pelvis:  bbox whose y-centre is in the mid-lower band, widest
                 aspect (w/h)
      - 4 arms:  bboxes with y-centre in the upper-mid region, excluding
                 torso. Sorted by y → top 2 = upper-arms, bottom 2 =
                 forearms. Within each pair: smaller x = arm_r (atlas-
                 left = char-right), larger x = arm_l.
      - 4 legs:  bboxes with y-centre in the lower region (y > pelvis_y).
                 Sorted by y → top 2 = thighs, bottom 2 = shins. L/R
                 same as arms.

    The atlas v3 prompt was authored to make this layout robust:
      Top: head
      Middle: torso (centre), arms (sides)
      Below middle: pelvis (centre), forearms (sides)
      Bottom: 4 legs in a row
    """
    n = len(bboxes)
    if n != 12:
        print(f"WARN: spatial labelling expects 12 bboxes, got {n}",
              file=sys.stderr)

    W, H = image_size
    out: List[str] = [""] * n
    used: set = set()

    def yc(i: int) -> float:
        return bboxes[i][1] + bboxes[i][3] / 2

    def xc(i: int) -> float:
        return bboxes[i][0] + bboxes[i][2] / 2

    def area(i: int) -> int:
        return bboxes[i][2] * bboxes[i][3]

    def aspect_h(i: int) -> float:
        # h/w — high for very tall thin shapes (sword)
        return bboxes[i][3] / max(1, bboxes[i][2])

    # 1. head = smallest y-centre.
    head_i = min(range(n), key=yc)
    out[head_i] = "head"
    used.add(head_i)

    # 2. weapon = largest h/w AND not already taken (sword is a tall blade).
    candidates = [i for i in range(n) if i not in used]
    weapon_i = max(candidates, key=aspect_h)
    out[weapon_i] = "weapon"
    used.add(weapon_i)

    # 3. torso_upper = largest area in the upper-middle band.
    candidates = [i for i in range(n) if i not in used]
    # Upper-middle band: y-centre between head bottom and ~60% of image.
    head_bottom = bboxes[head_i][1] + bboxes[head_i][3]
    upper_mid = [i for i in candidates if yc(i) < H * 0.6 and yc(i) > head_bottom]
    if not upper_mid:
        upper_mid = candidates
    torso_i = max(upper_mid, key=area)
    out[torso_i] = "torso_upper"
    used.add(torso_i)

    # 4. pelvis = widest (w/h) bbox in the mid-band, between torso and legs.
    torso_bottom = bboxes[torso_i][1] + bboxes[torso_i][3]
    candidates = [i for i in range(n) if i not in used]
    pelvis_band = [i for i in candidates
                   if torso_bottom <= yc(i) <= H * 0.75]
    if not pelvis_band:
        pelvis_band = candidates
    pelvis_i = min(pelvis_band, key=lambda i: aspect_h(i))   # widest = smallest h/w
    out[pelvis_i] = "pelvis"
    used.add(pelvis_i)

    # 5. Remaining bboxes = 4 arms (above pelvis y) + 4 legs (below).
    # When the AI generated >12 components (extra decorations, dropped
    # robe folds, etc.), we still want to find the four arm-pieces and
    # four leg-pieces that the canonical 12-bone rig requires. Strategy:
    # split candidates into arm-side (above pelvis_yc) and leg-side
    # (below). For each side we expect an L/R column structure (atlas
    # prompt mandates parts laid out in rows around the centre line).
    # Cluster by x-centre into LEFT (xc < image_centre) vs RIGHT
    # (xc >= image_centre) columns, then within each column take
    # top 2 by y (upper / fore for arms; upper / lower for legs).
    pelvis_yc = yc(pelvis_i)
    candidates = [i for i in range(n) if i not in used]
    image_xc = W / 2
    arms = [i for i in candidates if yc(i) <= pelvis_yc]
    legs = [i for i in candidates if yc(i) > pelvis_yc]

    # If counts wrong, fall back to top-by-y vs bottom-by-y split.
    if len(arms) < 4 or len(legs) < 4:
        sorted_by_y = sorted(candidates, key=yc)
        if len(arms) < 4:
            arms = sorted_by_y[:max(4, len(arms))]
        if len(legs) < 4:
            legs = sorted_by_y[-max(4, len(legs)):]

    def select_pair_per_column(
        idxs: List[int],
        top_label: str,
        bot_label: str,
        out_arr: List[str],
    ) -> None:
        """For each column (LEFT / RIGHT half), pick the bbox with smallest
        y as `_upper` (or top_label) and the bbox with largest y as
        `_fore`/`_lower` (or bot_label). Bboxes in between (excess
        components) are simply ignored — better to have 12 cleanly
        labelled parts than 14 confused ones.
        """
        prefix_l = top_label.split("_")[0]   # 'arm' or 'leg'
        # Determine LEFT/RIGHT character side from x-centre.
        # smaller xc → atlas-LEFT → character-RIGHT (since char faces
        # lower-right in atlas convention).
        left_col = [i for i in idxs if xc(i) < image_xc]
        right_col = [i for i in idxs if xc(i) >= image_xc]
        # If a column is empty (e.g. all 4 arms drifted to one side),
        # bisect by xc instead.
        if not left_col or not right_col:
            sorted_x = sorted(idxs, key=xc)
            half = len(sorted_x) // 2
            left_col = sorted_x[:half] if half else sorted_x[:1]
            right_col = sorted_x[half:] if half else sorted_x[1:]
        # Sort each column top→bottom; pick first as upper, last as lower.
        left_col_sorted = sorted(left_col, key=yc)
        right_col_sorted = sorted(right_col, key=yc)
        if left_col_sorted:
            out_arr[left_col_sorted[0]] = f"{prefix_l}_r_{top_label.split('_')[-1]}"
            if len(left_col_sorted) >= 2:
                out_arr[left_col_sorted[-1]] = f"{prefix_l}_r_{bot_label.split('_')[-1]}"
        if right_col_sorted:
            out_arr[right_col_sorted[0]] = f"{prefix_l}_l_{top_label.split('_')[-1]}"
            if len(right_col_sorted) >= 2:
                out_arr[right_col_sorted[-1]] = f"{prefix_l}_l_{bot_label.split('_')[-1]}"

    # Arms: per column, smallest y = upper-arm, largest y = forearm.
    select_pair_per_column(arms, "arm_upper", "arm_fore", out)
    # Legs: per column, smallest y = thigh (upper), largest y = shin (lower).
    select_pair_per_column(legs, "leg_upper", "leg_lower", out)

    return out


def assign_left_right_from_x(
    bboxes: List[Tuple[int, int, int, int]],
    labels: List[str],
) -> List[str]:
    """Resolve ambiguous left/right twins by their bbox x-position.

    The atlas was generated with the prompt 'character faces lower-right',
    so by convention pairs of arm_*_upper / arm_*_fore / leg_*_upper /
    leg_*_lower can be disambiguated: the bone *closer* to the screen-right
    edge belongs to the character's LEFT side (lower-right facing → their
    left arm is on screen-right, in the standard 2.5D RTS view).

    However atlas layout may not strictly follow that. We simply pair up
    any two same-prefix labels by x-coord: smaller-x → '_l', larger-x →
    '_r' (since prompt asked left to be on screen-right we flip if needed
    later by hand). If LLM disagrees, the operator can swap in the JSON.

    Spec convention (units-art-spec.md §3.1): bone names like 'arm_l_*'
    use the *character's* left, not the screen's. The character faces
    lower-right, so the character's LEFT side is on screen-RIGHT (their
    left arm appears on the right of the parts tray when laid flat).

    Therefore:
        larger  x  → label suffix '_l' (character-left)
        smaller x  → label suffix '_r' (character-right)
    The skeleton's facing/mirror runtime handles the actual mirror flip.
    """
    # Group bboxes by their bone family ('arm_upper', 'arm_fore', etc.).
    # When LLM assigns the same suffix-stripped label to two bboxes, force
    # _l/_r by x-coordinate.
    pairs = {}  # family → [(idx, x_centre)]
    for i, lbl in enumerate(labels):
        if not lbl:
            continue
        if lbl.endswith("_l_upper") or lbl.endswith("_r_upper"):
            family = lbl.replace("_l_upper", "_upper").replace(
                "_r_upper", "_upper")
        elif lbl.endswith("_l_fore") or lbl.endswith("_r_fore"):
            family = lbl.replace("_l_fore", "_fore").replace(
                "_r_fore", "_fore")
        elif lbl.endswith("_l_lower") or lbl.endswith("_r_lower"):
            family = lbl.replace("_l_lower", "_lower").replace(
                "_r_lower", "_lower")
        else:
            continue
        x, _, w, _ = bboxes[i]
        pairs.setdefault(family, []).append((i, x + w / 2))

    new_labels = list(labels)
    for family, members in pairs.items():
        if len(members) != 2:
            continue
        members.sort(key=lambda m: m[1])
        i_smaller_x, i_larger_x = members[0][0], members[1][0]
        # smaller x = screen-LEFT = character's RIGHT (since char faces
        # lower-right). Larger x = screen-right = character's LEFT.
        prefix = family.split("_", 1)[0]   # arm / leg
        suffix = family.split("_", 1)[1]   # upper / fore / lower
        new_labels[i_smaller_x] = f"{prefix}_r_{suffix}"
        new_labels[i_larger_x] = f"{prefix}_l_{suffix}"
    return new_labels


def default_pivot(bone: str, w: int, h: int) -> Tuple[int, int]:
    """Pivot in bbox-relative pixels.

    Joints sit AT the silhouette edge — drawing the bbox tightly around
    the bone means the joint is right at the bbox boundary, not h/8
    inside. Earlier h/8 inset caused visible gaps between upper-arm
    and forearm sprites (see v0.0.7 acceptance feedback).

    Convention:
      - upper arm / upper leg / forearm / shin / head: pivot sits at
        the EDGE that connects to the parent bone (shoulder = top,
        hip = top, elbow = top of forearm, knee = top of shin,
        neck = bottom of head). Tight = 0..2 px from the edge.
      - torso / pelvis: rotate around the geometric centre of the bbox.
      - weapon: pivot at the GRIP. Grips are usually drawn at one end
        of the weapon sprite. We assume the operator draws weapons
        VERTICALLY with the blade up and grip down (see prompt
        template), so the grip sits at the bottom-centre of the bbox.
        We pull in slightly (h/12) to land in the centre of the
        cross-guard rather than the very last pixel.
    """
    cx = w // 2
    if bone == "torso_upper":
        return (cx, h // 2)
    if bone == "pelvis":
        return (cx, h // 2)
    if bone == "head":
        return (cx, h - 2)             # neck = very bottom of head bbox
    if bone == "weapon":
        # Weapon sprites are drawn vertically. The atlas convention
        # in v0.0.7 leaves the orientation up to Gemini — typically
        # blade UP, grip + pommel DOWN. The pivot lands inside the
        # GRIP wrap so that, after the rig applies a 180° "carried
        # at the side" rotation in idle/walk, the hand wraps the
        # grip cleanly. Empirically the grip's centre sits at ~85%
        # down from the top of the bbox.
        return (cx, int(h * 0.85))
    if bone.endswith("_fore"):
        return (cx, 2)                 # elbow = very top of forearm bbox
    if bone.endswith("_lower"):
        return (cx, 2)                 # knee = very top of shin bbox
    if bone.endswith("_upper"):
        return (cx, 2)                 # shoulder/hip = very top of upper bbox
    return (cx, h // 2)


def write_overlay(
    atlas_path: Path,
    bboxes: List[Tuple[int, int, int, int]],
    labels: List[str],
    pivots: List[Tuple[int, int]],
    out_path: Path,
) -> None:
    img = Image.open(atlas_path).convert("RGBA")
    draw = ImageDraw.Draw(img)
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 16)
    except OSError:
        font = ImageFont.load_default()
    for (x, y, w, h), lbl, (px, py) in zip(bboxes, labels, pivots):
        # bbox green outline
        draw.rectangle(
            [x, y, x + w - 1, y + h - 1],
            outline=(0, 200, 0, 255),
            width=2,
        )
        # pivot red cross (pivots are bbox-relative)
        cx, cy = x + px, y + py
        draw.line([cx - 6, cy, cx + 6, cy], fill=(220, 0, 0, 255), width=2)
        draw.line([cx, cy - 6, cx, cy + 6], fill=(220, 0, 0, 255), width=2)
        # label above bbox
        draw.text((x, max(0, y - 18)), lbl, fill=(0, 0, 0, 255), font=font)
    img.save(out_path, "PNG")


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    ap.add_argument("atlas", type=Path)
    ap.add_argument("output_json", type=Path)
    ap.add_argument("--bg-threshold", type=int, default=240)
    ap.add_argument("--min-component-px", type=int, default=200)
    ap.add_argument("--debug-overlay", type=Path, default=None)
    ap.add_argument("--skip-llm", action="store_true",
                    help="Skip LLM labelling; emit numeric labels (debug)")
    ap.add_argument(
        "--rgba-out", type=Path, default=None,
        help="Also write a transparent-bg RGBA copy of the atlas to this "
             "path (chroma-keyed by --bg-threshold). Runtime should load "
             "this file via AtlasTexture; the original white-bg atlas is "
             "kept as the canonical source for re-running atlas_infer."
    )
    args = ap.parse_args()

    if not args.atlas.exists():
        print(f"ERROR: atlas not found: {args.atlas}", file=sys.stderr)
        return 1

    print(f"[atlas_infer] reading {args.atlas}")
    img = Image.open(args.atlas).convert("RGB")
    print(f"[atlas_infer] flood-fill scan @ threshold={args.bg_threshold}")
    bboxes = find_components(
        img,
        bg_threshold=args.bg_threshold,
        min_component_px=args.min_component_px,
    )
    print(f"[atlas_infer] found {len(bboxes)} components")
    for i, (x, y, w, h) in enumerate(bboxes):
        print(f"  [{i:2d}] bbox=({x:4d},{y:4d},{w:4d},{h:4d}) area={w*h}")

    if len(bboxes) != 12:
        print(
            f"WARN: expected 12 components, got {len(bboxes)}. "
            "atlas may have touching parts or stray AA noise. Adjust "
            "--bg-threshold or --min-component-px, or re-generate atlas.",
            file=sys.stderr,
        )

    # Stage 2: PURE SPATIAL classification (no LLM needed at all).
    # Empirically Gemini struggled with 6-way arm-vs-leg classification
    # on tiny crops without context (~70% accuracy). The atlas prompt
    # already constrains layout (head top, torso+arms middle, pelvis
    # below, legs bottom), so we can identify each part purely by its
    # bbox spatial position. See `assign_spatial_labels` for the rules.
    if args.skip_llm:
        labels = [f"part_{i}" for i in range(len(bboxes))]
    else:
        labels = assign_spatial_labels(bboxes, img.size)
        for i, lbl in enumerate(labels):
            x, y, w, h = bboxes[i]
            print(f"  bbox {i}: pos=({x:4d},{y:4d}) {w:3d}x{h:3d}"
                  f" → {lbl or 'UNASSIGNED'}")

    # Stage 3: pivots
    pivots = [
        default_pivot(lbl, w, h) if lbl in BONE_Z else (w // 2, h // 2)
        for (_, _, w, h), lbl in zip(bboxes, labels)
    ]

    # Build atlas.json — emit in canonical order from BONE_KEYS, skip any
    # not labelled. We output joint_to_parent in pixel-coords RELATIVE TO
    # the parent's bbox top-left, so runtime can directly attach a child
    # bone's pivot to that point in the parent sprite.
    parts: Dict[str, Dict] = {}
    label_to_idx = {lbl: i for i, lbl in enumerate(labels) if lbl}
    for bone in BONE_KEYS:
        if bone not in label_to_idx:
            print(f"  WARN: bone '{bone}' not classified, skipping",
                  file=sys.stderr)
            continue
        i = label_to_idx[bone]
        x, y, w, h = bboxes[i]
        px, py = pivots[i]
        entry: Dict = {
            "bbox": [x, y, w, h],
            "pivot": [px, py],
            "z": BONE_Z[bone],
        }
        parent = BONE_PARENT.get(bone)
        if parent is not None and parent in label_to_idx:
            parent_bbox = bboxes[label_to_idx[parent]]
            jx, jy = default_joint_in_parent(bone, parent_bbox)
            entry["joint_to_parent"] = [jx, jy]
        parts[bone] = entry

    img_w, img_h = img.size
    # `image` field: prefer the RGBA copy if requested, else original.
    image_field = (
        args.rgba_out.name if args.rgba_out
        else args.atlas.name
    )
    atlas_json = {
        "atlas_id": args.output_json.parent.name + "_v2",
        "image": image_field,
        "image_source": args.atlas.name,
        "image_size": [img_w, img_h],
        "bg_color_keyout": [255, 255, 255],
        "bg_threshold": args.bg_threshold,
        "_doc": (
            "Generated by tools/art/atlas_infer.py. bbox = atlas pixel "
            "coords [x,y,w,h]. pivot = bbox-relative pixels [px,py]. "
            "Operator must validate against atlas.png in the dev overlay "
            "scene before committing — see units-art-spec.md §3.5.1."
        ),
        "parts": parts,
    }

    args.output_json.parent.mkdir(parents=True, exist_ok=True)
    args.output_json.write_text(json.dumps(atlas_json, indent=2))
    print(f"[atlas_infer] wrote {args.output_json} "
          f"({len(parts)}/{len(BONE_KEYS)} bones)")

    if args.debug_overlay:
        write_overlay(args.atlas, bboxes, labels, pivots, args.debug_overlay)
        print(f"[atlas_infer] overlay → {args.debug_overlay}")

    # Optional: produce a transparent-bg RGBA copy for the runtime to use.
    # We keep the original white-bg atlas as the canonical source so we can
    # re-run this script if the spec or labelling logic changes.
    if args.rgba_out:
        # Import lazily so atlas_infer doesn't require keyout_white when
        # the user only wants labelling.
        sys.path.insert(0, str(Path(__file__).parent))
        from keyout_white import keyout_white  # type: ignore
        src = Image.open(args.atlas)
        # IMPORTANT: keep crop=False / feather=0 — atlas part bboxes
        # would shift if we cropped or softened the silhouette.
        rgba = keyout_white(
            src,
            threshold=args.bg_threshold,
            feather=0,
            crop=False,
            padding=0,
        )
        args.rgba_out.parent.mkdir(parents=True, exist_ok=True)
        rgba.save(args.rgba_out, "PNG")
        print(f"[atlas_infer] RGBA atlas → {args.rgba_out} "
              f"({rgba.size[0]}x{rgba.size[1]})")

    return 0 if len(parts) == len(BONE_KEYS) else 2


if __name__ == "__main__":
    sys.exit(main())
