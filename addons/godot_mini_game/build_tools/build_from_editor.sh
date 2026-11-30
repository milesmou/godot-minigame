#!/usr/bin/env bash
set -euo pipefail

JOB_DIR="$1"
GODOT_TAG="$2"
EMSDK_VERSION="$3"
EDITOR_COMMIT="$4"
export EXPECTED_SOURCE_COMMIT="$5"
shift 5

if command -v wslpath >/dev/null 2>&1 && [[ "$JOB_DIR" =~ ^[A-Za-z]:/ ]]; then
    JOB_DIR="$(wslpath -u "$JOB_DIR")"
fi
exec > "${JOB_DIR}/build.log" 2>&1

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
export PATH="$HOME/.local/bin:$PATH:$HOME/.linuxbrew/bin:/home/linuxbrew/.linuxbrew/bin:/opt/homebrew/bin:/usr/local/bin"
export GODOT_MINIGAME_BUILD_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/godot-mini-game-editor"
export TEMPLATE_REVISION=2
export EDITOR_COMMITS=""
if [[ "$EDITOR_COMMIT" != "$EXPECTED_SOURCE_COMMIT" ]]; then
    export EDITOR_COMMITS="$EDITOR_COMMIT"
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "Missing required command: python3" >&2
    exit 1
fi

mkdir -p "$GODOT_MINIGAME_BUILD_DIR"
python3 - "${SCRIPT_DIR}/build_wasm_template.sh" "$GODOT_TAG" "$EMSDK_VERSION" "$JOB_DIR" "$@" <<'PY'
import fcntl
import os
import subprocess
import sys

lock_path = os.path.join(os.environ["GODOT_MINIGAME_BUILD_DIR"], "build.lock")
with open(lock_path, "a") as lock:
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit("Another template build is using the compiler cache.")
    sys.exit(subprocess.call(["bash", *sys.argv[1:]], pass_fds=(lock.fileno(),)))
PY
