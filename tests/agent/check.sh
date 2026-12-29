#!/usr/bin/env bash
# =============================================================================
# tests/agent/check.sh [sessions] — can the hardened agent still work?
# Runs real Claude Code sessions in the hardened container (measure.sh) and fails
# unless all of them complete and every Bash command ran as UID 10001.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")")}"
sessions="${1:-3}"
results="$LAB_ROOT/evidence/agent-sessions-hardened.tsv"

rm -f "$results"
bash "$LAB_ROOT/tests/agent/measure.sh" hardened "$sessions"

awk -F'\t' -v expected="$((3 * sessions))" '
  NR == 1 { next }
  $4 == "completed" && ($2 != "bash" || $7 == "ran as 10001") { completed++; next }
  { print "unexpected: " $0 }
  END {
    printf "agent sessions: %d of %d as expected\n", completed, expected
    exit completed != expected
  }' "$results"
