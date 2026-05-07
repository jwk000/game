#!/usr/bin/env bash
# v0.0.8 — Launch the interactive sequence-frame atlas preview tool.
#
# Discovers every art/units_seq/<race>/<unit_id>/ that has an atlas.json
# and lets you click through units + animations + directions live.
#
# Quick reference (full controls in scenes/dev/seq_preview.gd header):
#   ↑ / ↓        cycle units
#   ← / →        cycle animations
#   1 2 3 4 5    request idle / walk / attack / hit / die
#   Q W E        snap direction to SE / NE / SW
#   F            toggle horizontal flip (verify SW / NW mirror look)
#   Space        pause / resume
#   [ ]          step ±1 frame (when paused)
#   R            restart current animation
#   D            toggle debug bbox draw
#   Esc          quit
#
# State-machine demo: spec §5.2 transition rules can be eyeballed by
# clicking actions in this preview tool. The status overlay shows
#   state=...  (the rig's current state — may differ from your last click)
#   queued=... (action waiting for the current one-shot to finish)
#   bounce→... (where hit will return to when its 0.5s timer ends)
#
# Try: press 2 (walk), then 3 (attack) mid-walk — attack starts. Press
# 1 (idle) mid-attack — status shows "queued=idle" until attack ends,
# then transitions to idle. Press 4 (hit) during walk — flashes white,
# returns to walk. Press 5 (die) — sticky, no further transitions.
#
# If you see "(no atlases — run gen_unit_sequence_atlas.py)" the preview
# tool launched but no atlas.png/atlas.json pairs exist yet. Generate them
# first:
#
#   tools/art/gen_unit_sequence_atlas.py --unit h1_squire
#   tools/art/gen_unit_sequence_atlas.py --unit h1_squire \
#       --stages process,pack
#
# Usage:
#   tools/visual_qa/preview_seq.sh           # launch full GUI
#   tools/visual_qa/preview_seq.sh --help    # godot's --help
#
# Re-runs from anywhere; pushes/pops the project root.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

cd "$PROJECT_ROOT"

# Pre-flight: warn (non-fatal) if no atlases exist yet, so first-time users
# know what to do without having to read the GUI's tiny status label.
ATLAS_COUNT=0
if [[ -d art/units_seq ]]; then
    ATLAS_COUNT=$(find art/units_seq -mindepth 3 -name atlas.json 2>/dev/null | wc -l | tr -d ' ')
fi
if [[ "$ATLAS_COUNT" == "0" ]]; then
    cat <<'EOF' >&2
[preview_seq] WARNING: no atlas.json found under art/units_seq/.
              The preview will open but the unit list will be empty.
              Generate at least one unit first, e.g.:
                tools/art/gen_unit_sequence_atlas.py --unit h1_squire
              See docs/03-units-races/units-sequence-atlas-spec.md for the
              full pipeline.

EOF
fi

exec godot --path . scenes/dev/seq_preview.tscn "$@"
