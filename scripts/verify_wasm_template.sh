#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
export GODOT_MINIGAME_TEMPLATE_CONTRACT="${PROJECT_DIR}/support-matrix.json"
exec bash "${PROJECT_DIR}/addons/godot_minigame/editor/build_tools/verify_wasm_template.sh" "$@"
