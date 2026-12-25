#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "Checking architectural boundaries in sim/..."
if grep -rnE --include="*.gd" 'extends[[:space:]]+(Node|Node2D|Control)' sim/; then
  echo "FAIL: Found Node/Node2D/Control inheritance inside sim/"
  exit 1
fi

if grep -rnE --include="*.gd" '\bui/|res://ui/' sim/; then
  echo "FAIL: Found ui/ reference inside sim/"
  exit 1
fi

if grep -rnE --include="*.gd" '(^|[^.])\b(randi|randf)\s*\(|\b(Time|OS)\b' sim/; then
  echo "FAIL: Found forbidden global RNG or Time/OS usage inside sim/"
  exit 1
fi

echo "Running Godot headless import..."
IMPORT_OUTPUT="$(timeout 30s godot --headless --path . --import 2>&1)" || {
  echo "$IMPORT_OUTPUT"
  echo "FAIL: godot --import failed"
  exit 1
}
echo "$IMPORT_OUTPUT"
if grep -q "SCRIPT ERROR" <<<"$IMPORT_OUTPUT"; then
  echo "FAIL: SCRIPT ERROR detected during --import"
  exit 1
fi

echo "Running Godot headless simulation test..."
RUN_OUTPUT="$(timeout 30s godot --headless --path . --script res://tests/run_headless.gd 2>&1)" || {
  echo "$RUN_OUTPUT"
  echo "FAIL: godot --script exited non-zero"
  exit 1
}
echo "$RUN_OUTPUT"

if grep -q "SCRIPT ERROR" <<<"$RUN_OUTPUT"; then
  echo "FAIL: SCRIPT ERROR detected during test run"
  exit 1
fi

FINAL_LINE="$(tail -n 1 <<<"$RUN_OUTPUT" | tr -d '\r')"
if [[ "$FINAL_LINE" != "PASS" ]]; then
  echo "FAIL: Expected final line 'PASS', got '$FINAL_LINE'"
  exit 1
fi

echo "Running test suite (tests/run_tests.sh)..."
bash "$ROOT_DIR/tests/run_tests.sh"

echo "All checks passed."
