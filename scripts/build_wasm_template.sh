#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
export GODOT_MINIGAME_TEMPLATE_CONTRACT="${PROJECT_DIR}/support-matrix.json"
export GODOT_MINIGAME_BUILD_DIR="${GODOT_MINIGAME_BUILD_DIR:-${PROJECT_DIR}/build_wasm}"
export GODOT_MINIGAME_RELEASE_PROFILE=1
exec bash "${PROJECT_DIR}/addons/godot-minigame/editor/build-tools/build_wasm_template.sh" "$@"
