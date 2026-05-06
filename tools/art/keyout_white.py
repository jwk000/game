#!/usr/bin/env python3
"""
v0.0.6 art pipeline utility — chroma-key white background to transparent.

AI image models (Gemini, Seedream, etc.) reliably ignore "transparent
background" prompts and always render onto a solid background. The
animal-mediakit OpenAI gpt-image-2 endpoint that *does* support
transparency is currently 400-erroring (animal-gateway issue), so we
work around it by:

    1. Asking the model for "pure white background, single centered subject"
    2. Running this script to:
       a. Replace near-white pixels with full alpha (transparent)
       b. Soft-edge the alpha channel near edges (avoid jaggy 1px border)
       c. Crop to the subject's bounding box
       d. Save as RGBA PNG

Usage:
    python3 tools/art/keyout_white.py INPUT.png OUTPUT.png
        [--threshold 240]    # min RGB value treated as background
        [--feather 2]        # px of soft edge between subject and bg
        [--no-crop]          # skip auto-crop to bbox
        [--padding 8]        # px padding around bbox after crop

Design notes
────────────
- Threshold default 240 keeps faint anti-aliased edges while removing the
  flat white. Set higher (250+) for very clean models, lower (220) when
  the background has dithering.
- Feathering uses Gaussian blur on the alpha channel only, so it doesn't
  create halos around the subject — the RGB stays sharp.
- Auto-crop saves disk + makes pivot/anchor calibration easier (we know
  the subject fills the entire frame).
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image, ImageFilter


def keyout_white(
    img: Image.Image,
    threshold: int = 240,
    feather: int = 2,
    crop: bool = True,
    padding: int = 8,
) -> Image.Image:
    """Convert white-background image to RGBA with transparent bg."""
    if img.mode != "RGBA":
        img = img.convert("RGBA")

    # Build alpha channel: pixels with all RGB >= threshold are bg.
    pixels = img.load()
    w, h = img.size
    for y in range(h):
        for x in range(w):
            r, g, b, _ = pixels[x, y]
            if r >= threshold and g >= threshold and b >= threshold:
                # Distance from threshold — pixels exactly at white get
                # alpha=0; pixels at threshold-1 get alpha=255 (sharp).
                # We use the min channel as the "darkest tint" indicator
                # because subjects always have at least one channel below
                # threshold, while bg has all three above.
                pixels[x, y] = (r, g, b, 0)
            else:
                # Subject pixel: keep RGB, alpha=255.
                # Optional: use the min(r,g,b) below threshold as a soft
                # alpha hint, but a hard cut keeps the silhouette crisp.
                pixels[x, y] = (r, g, b, 255)

    # Soft-feather the alpha channel near the silhouette edge.
    if feather > 0:
        r, g, b, a = img.split()
        a = a.filter(ImageFilter.GaussianBlur(radius=feather))
        # Re-clamp: pixels that were fully opaque should stay near-fully
        # opaque after blur; only the transition band softens.
        img = Image.merge("RGBA", (r, g, b, a))

    if crop:
        bbox = img.getbbox()
        if bbox is not None:
            x0, y0, x1, y1 = bbox
            x0 = max(0, x0 - padding)
            y0 = max(0, y0 - padding)
            x1 = min(img.width, x1 + padding)
            y1 = min(img.height, y1 + padding)
            img = img.crop((x0, y0, x1, y1))

    return img


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                  formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", type=Path)
    ap.add_argument("output", type=Path)
    ap.add_argument("--threshold", type=int, default=240,
                    help="Min RGB value treated as background (default 240)")
    ap.add_argument("--feather", type=int, default=2,
                    help="Px of soft edge between subject and bg (default 2)")
    ap.add_argument("--no-crop", dest="crop", action="store_false",
                    help="Skip auto-crop to bounding box")
    ap.add_argument("--padding", type=int, default=8,
                    help="Px padding around bbox after crop (default 8)")
    args = ap.parse_args()

    if not args.input.exists():
        print(f"ERROR: input not found: {args.input}", file=sys.stderr)
        return 1

    args.output.parent.mkdir(parents=True, exist_ok=True)

    src = Image.open(args.input)
    out = keyout_white(src,
                       threshold=args.threshold,
                       feather=args.feather,
                       crop=args.crop,
                       padding=args.padding)
    out.save(args.output, "PNG")
    print(f"OK  {args.input} ({src.size[0]}x{src.size[1]}) → "
          f"{args.output} ({out.size[0]}x{out.size[1]})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
