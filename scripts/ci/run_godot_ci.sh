#!/usr/bin/env bash
# Bounded Godot invocation. A GDScript runtime/parse error is a CI failure
# even if the engine exits zero; don't rely on a broken test calling quit().
set -uo pipefail
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
timeout --signal=TERM --kill-after=5s 90s "${GODOT_BIN:-godot}" "$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
if [[ "$status" -ne 0 ]]; then
  if [[ "$status" -eq 124 || "$status" -eq 137 ]]; then
    echo "::error::Godot exceeded its 90-second execution limit"
  fi
  exit "$status"
fi
if grep -Eq 'SCRIPT ERROR:|Parse Error:|ERROR: FAIL:' "$log"; then
  echo "::error::Godot emitted a script error, parse error or failing assertion"
  exit 1
fi
