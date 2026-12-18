#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "Usage: scripts/verify_wasm_template.sh <template.zip|template-directory>" >&2
    exit 1
fi

for command_name in brotli node unzip wasm-validate xxd; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
        echo "Missing required validation command: $command_name" >&2
        exit 1
    fi
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

INPUT_PATH="$1"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT

if [ -d "$INPUT_PATH" ]; then
    PACKAGE_DIR="$INPUT_PATH"
else
    unzip -q "$INPUT_PATH" -d "$TEMP_DIR/package"
    PACKAGE_DIR="$TEMP_DIR/package"
fi

if [ -n "$(find "$PACKAGE_DIR" -type l -print -quit)" ]; then
    echo "Template bundle must not contain symbolic links" >&2
    exit 1
fi
DLINK=false
EXPECTED_FILES_ARRAY=(godot.js godot.wasm.br template.json)
if [ -e "${PACKAGE_DIR}/godot.side.wasm.br" ]; then
    DLINK=true
    EXPECTED_FILES_ARRAY=(godot.js godot.wasm.br godot.side.wasm.br template.json)
fi
EXPECTED_FILES="$(printf '%s\n' "${EXPECTED_FILES_ARRAY[@]}" | LC_ALL=C sort)"
ACTUAL_FILES="$(
    cd "$PACKAGE_DIR"
    find . -type f -print | sed 's#^\./##' | LC_ALL=C sort
)"
if [ "$ACTUAL_FILES" != "$EXPECTED_FILES" ]; then
    if [ "$DLINK" = true ]; then
        echo "Template bundle must contain exactly the four dlink contract files: godot.js, godot.wasm.br, godot.side.wasm.br, template.json" >&2
    else
        echo "Template bundle must contain exactly the three static contract files: godot.js, godot.wasm.br, template.json" >&2
    fi
    echo "Expected:" >&2
    printf '%s\n' "$EXPECTED_FILES" >&2
    echo "Actual:" >&2
    printf '%s\n' "${ACTUAL_FILES:-<none>}" >&2
    exit 1
fi

for required in "${EXPECTED_FILES_ARRAY[@]}"; do
    if [ ! -s "${PACKAGE_DIR}/${required}" ]; then
        echo "Template bundle is missing or has an empty $required" >&2
        exit 1
    fi
done

identity="$(node "$SCRIPT_DIR/template_manifest.cjs" verify "$PACKAGE_DIR")"
read -r FILE_VERSION FILE_COMMIT <<< "$identity"

node --check "${PACKAGE_DIR}/godot.js"
brotli --decompress --force --output="${TEMP_DIR}/godot.wasm" "${PACKAGE_DIR}/godot.wasm.br"
if [ "$(xxd -p -l 4 "${TEMP_DIR}/godot.wasm")" != "0061736d" ]; then
    echo "Decompressed main artifact is not a WebAssembly module" >&2
    exit 1
fi
# WABT disables threads and exception handling by default. Explicitly disable
# SIMD so the complete mini-game feature contract is enforced. Static bundles
# keep exception handling disabled; legacy dlink bundles need it on Godot 4.8+.
VALIDATE_FLAGS=(--disable-simd)
VERSION_MAJOR="${FILE_VERSION%%.*}"
VERSION_MINOR="${FILE_VERSION#*.}"
VERSION_MINOR="${VERSION_MINOR%%.*}"
if [ "$DLINK" = true ]; then
    brotli --decompress --force --output="${TEMP_DIR}/godot.side.wasm" "${PACKAGE_DIR}/godot.side.wasm.br"
    if [ "$(xxd -p -l 4 "${TEMP_DIR}/godot.side.wasm")" != "0061736d" ]; then
        echo "Decompressed side artifact is not a WebAssembly module" >&2
        exit 1
    fi
    if (( VERSION_MAJOR > 4 || (VERSION_MAJOR == 4 && VERSION_MINOR >= 8) )); then
        VALIDATE_FLAGS+=(--enable-exception-handling)
    fi
fi
wasm-validate "${VALIDATE_FLAGS[@]}" "${TEMP_DIR}/godot.wasm"
if [ "$DLINK" = true ]; then
    wasm-validate "${VALIDATE_FLAGS[@]}" "${TEMP_DIR}/godot.side.wasm"
    node "${SCRIPT_DIR}/verify_wasm_bridge.cjs" \
        "${TEMP_DIR}/godot.wasm" \
        "${PACKAGE_DIR}/godot.js" \
        "${TEMP_DIR}/godot.side.wasm"
else
    node "${SCRIPT_DIR}/verify_wasm_bridge.cjs" \
        "${TEMP_DIR}/godot.wasm" \
        "${PACKAGE_DIR}/godot.js"
fi

echo "Template bundle is valid: Godot $FILE_VERSION ($FILE_COMMIT)"
