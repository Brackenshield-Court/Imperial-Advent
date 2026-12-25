#!/usr/bin/env bash
# Runs every tests/test_*.gd. A test passes only if it exits 0, ends with PASS
# and prints no SCRIPT ERROR.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

import_output="$(timeout 60s godot --headless --path . --import 2>&1)" || {
  echo "$import_output"; echo "FAIL: godot --import failed"; exit 1; }
if grep -q "SCRIPT ERROR" <<<"$import_output"; then
  echo "$import_output"; echo "FAIL: SCRIPT ERROR during --import"; exit 1
fi

failed=0
for test in tests/test_*.gd; do
  echo "=== $test"
  output="$(timeout 120s godot --headless --path . --script "res://$test" 2>&1)"
  status=$?
  echo "$output"
  last="$(tail -n 1 <<<"$output" | tr -d '\r')"
  if [[ $status -ne 0 || "$last" != "PASS" ]] || grep -q "SCRIPT ERROR" <<<"$output"; then
    echo "--- FAILED: $test (exit $status)"
    failed=1
  fi
done

if [[ $failed -ne 0 ]]; then echo "Some tests failed."; exit 1; fi
echo "All tests passed."
