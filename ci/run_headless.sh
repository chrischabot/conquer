#!/usr/bin/env bash
# CI runner for the Project Conquer headless test suite.
#
# On a fresh checkout, Godot's `.godot/` cache is empty so `class_name`
# globals are unresolvable AND none of the art assets have been imported
# into Godot's internal format. We prime both with a two-phase approach:
#
#   Phase 1 — `godot --import`
#     Imports every .glb / .jpg / .ttf under res:// into `.godot/imported/`.
#     Godot exits naturally when the import queue drains. With ~700 Kenney
#     + Poly Haven assets this typically takes 30-90 s on first run.
#
#   Phase 2 — `godot --editor --quit-after 600`
#     Brief headless editor pass purely to produce
#     `global_script_class_cache.cfg` (the script-class registry). The
#     `--editor` startup is what registers `class_name` globals;
#     `--import` alone is not sufficient.
#
# Phase 1 is skipped when `.godot/imported/` already exists. Phase 2 is
# skipped only when the class cache exists AND is newer than every .gd
# script in the project — a stale cache (e.g. restored from an old sync, or
# left over after adding new classes) silently breaks class_name resolution,
# so it must be rebuilt rather than trusted.
#
# Exits with the test suite's exit code (0 = all passed, non-zero = failure).

set -euo pipefail

GODOT="${GODOT:-godot}"
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CACHE_FILE="$PROJECT_DIR/.godot/global_script_class_cache.cfg"
IMPORT_DIR="$PROJECT_DIR/.godot/imported"
IMPORT_LOG="$(mktemp -t project_conquer_import.XXXXXX.log)"
CLASS_LOG="$(mktemp -t project_conquer_class.XXXXXX.log)"
trap 'rm -f "$IMPORT_LOG" "$CLASS_LOG"' EXIT

needs_import=0
if [[ ! -d "$IMPORT_DIR" ]]; then
    needs_import=1
fi

needs_classes=0
if [[ ! -f "$CACHE_FILE" ]]; then
    needs_classes=1
elif [[ -n "$(find "$PROJECT_DIR" -name '*.gd' -newer "$CACHE_FILE" -print -quit 2>/dev/null)" ]]; then
    echo "[ci] Script-class cache is older than project scripts; rebuilding it."
    needs_classes=1
fi

if [[ "$needs_import" -eq 1 ]]; then
    echo "[ci] Phase 1/2: Importing third-party CC0 assets (first run only)..."
    "$GODOT" --headless --import --path "$PROJECT_DIR" > "$IMPORT_LOG" 2>&1 || true
    echo "[ci] Phase 1 complete; .godot/imported/ populated."
fi

if [[ "$needs_classes" -eq 1 ]]; then
    echo "[ci] Phase 2/2: Building script-class registry..."
    "$GODOT" --headless --editor --path "$PROJECT_DIR" --quit-after 600 \
        > "$CLASS_LOG" 2>&1 || true

    if [[ ! -f "$CACHE_FILE" ]]; then
        echo "[ci] ERROR: global_script_class_cache.cfg not produced after Phase 2"
        echo "[ci] --- import log (tail) ---"
        tail -30 "$IMPORT_LOG"
        echo "[ci] --- class-cache log (tail) ---"
        tail -30 "$CLASS_LOG"
        exit 2
    fi
    echo "[ci] Phase 2 complete; class cache ready."
fi

# Run the headless test suite.
exec "$GODOT" --headless --path "$PROJECT_DIR" -s tests/run_tests.gd