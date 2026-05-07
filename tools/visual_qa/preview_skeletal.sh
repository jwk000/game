#!/usr/bin/env bash
# Launch the interactive skeletal-rig preview tool.
#
# Discovers every art/units_skeletal/<race>/<unit_id>/ that has an
# atlas.json and lets you click through units + animations live.
# See scenes/dev/skeletal_preview.gd for keyboard shortcuts.
#
# Usage:
#   tools/visual_qa/preview_skeletal.sh
#
# Re-runs from anywhere; pushes/pops the project root.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

cd "$PROJECT_ROOT"
exec godot --path . scenes/dev/skeletal_preview.tscn "$@"
