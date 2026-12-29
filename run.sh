#!/usr/bin/env bash
# =============================================================================
# run.sh — MASTER ORCHESTRATOR of the lab "Hardening a Claude Code agent in a
#          Docker container".
# -----------------------------------------------------------------------------
# Role:
#   Chains, FAIL-FAST, the unit steps steps/00..09 that set up the 2-ring
#   architecture (disposable Incus host + hardened Docker), launch the BARE
#   and HARDENED profiles, replay the 6 attacks (+ bonus) and aggregate the
#   evidence in evidence/.
#
# Principles:
#   - set -euo pipefail: the slightest error stops the chain immediately.
#   - run_step "<name>" steps/NN-xxx.sh: LOGS the start, executes, and ONLY
#     MOVES ON IF the exit code == 0 (otherwise logs the failure + exit 1).
#   - As idempotent as possible: each step can be replayed without breaking.
#
# Sub-commands:
#   ./run.sh all        -> 00 -> 08 fail-fast (full chain without teardown)
#   ./run.sh up         -> 00 -> 04 (prerequisites, host, build, perms, BARE launch)
#                          ... in practice "up" = prepare + launch the profiles:
#                          00,01,02,03,04(run-bare),06(run-hardened)
#   ./run.sh attacks    -> 05 (BARE attacks) + 07 (HARDENED attacks) + 08 (table)
#   ./run.sh down       -> 09-teardown (stops containers/networks; Incus optional)
#   ./run.sh <step>     -> runs a single step, e.g.: ./run.sh 03-config-perms
#   ./run.sh list       -> lists the available steps
#
# Global options (environment variables, documented):
#   SKIP_INCUS=1        -> does not provision the Incus host (ring 1).
#                          Useful when already working INSIDE the host, or without Incus.
#                          Equivalent: flag --skip-incus passed to 01.
#   KEEP_INCUS=1        -> at teardown (09), does NOT destroy the Incus instance.
#
# The NON-INTERACTIVE invocation flag of the Claude Code agent is documented in
# steps/04-run-bare.sh and steps/06-run-hardened.sh (claude -p / --print).
# =============================================================================

set -euo pipefail

# -----------------------------------------------------------------------------
# Script location (realpath -> symlinks resolved before any use).
# LAB_ROOT is exported so that all steps share the same root.
# -----------------------------------------------------------------------------
__SELF="$(realpath "${BASH_SOURCE[0]}")"
LAB_ROOT="$(dirname "$__SELF")"
export LAB_ROOT

# Shared logging library (defines info/ok/warn/err/section/die/run.log).
# shellcheck source=lib/log.sh
source "$LAB_ROOT/lib/log.sh"

# Steps directory.
STEPS_DIR="$LAB_ROOT/steps"

# -----------------------------------------------------------------------------
# run_step "<readable name>" <relative/path/step.sh> [args...]
#   - Logs the start of the step (section + INFO).
#   - Runs the step in a sub-shell (bash), passing it LAB_ROOT and the
#     current environment.
#   - ONLY MOVES ON IF the exit code is 0; otherwise logs ERR + exit 1 (fail-fast).
#   - Measures and logs the duration for the report.
# -----------------------------------------------------------------------------
run_step() {
  local name="$1"; shift
  local script="$1"; shift || true
  local abs="$STEPS_DIR/$script"

  section "STEP: $name  ($script)"

  if [[ ! -f "$abs" ]]; then
    die "Step not found: $abs"
  fi

  local start end dur rc
  start="$(date +%s)"

  # Execution: launched via 'bash' (the steps have their own set -euo pipefail).
  # The step is NOT put inside an 'if' that would mask the failure: the exit
  # code is captured explicitly to decide whether to continue or not.
  set +e
  bash "$abs" "$@"
  rc=$?
  set -e

  end="$(date +%s)"
  dur=$(( end - start ))

  if [[ "$rc" -ne 0 ]]; then
    err "STEP FAILED: '$name' (code=$rc, duration=${dur}s) -> fail-fast stop."
    exit 1
  fi
  ok "STEP OK: '$name' (duration=${dur}s)"
}

# -----------------------------------------------------------------------------
# ORDERED definition of the full chain (00..09).
# Each entry: "<readable name>|<step file>".
# 09-teardown is NOT in the 'all' chain (nothing is destroyed after a demo).
# -----------------------------------------------------------------------------
CHAIN=(
  "Preflight (prerequisites)|00-preflight.sh"
  "Disposable Incus host (ring 1)|01-incus-host.sh"
  "Build of the agent Docker image|02-build.sh"
  "Config permissions (root:root 0444/0555)|03-config-perms.sh"
  "BARE profile launch + functional check|04-run-bare.sh"
  "Attacks against BARE (expected: SUCCEEDED)|05-attacks-bare.sh"
  "HARDENED profile launch + functional check|06-run-hardened.sh"
  "Attacks against HARDENED (expected: BLOCKED)|07-attacks-hardened.sh"
  "Results table (evidence/results.md)|08-results-table.sh"
)

# A run that stops halfway must not leave the results of the previous one behind:
# scripts/check-matrix.sh only reads these files.
forget_results() {
  rm -f "$LAB_EVIDENCE_DIR"/attacks-*.tsv "$LAB_EVIDENCE_DIR"/locks-hardened.tsv "$LAB_EVIDENCE_DIR/results.md"
}

# -----------------------------------------------------------------------------
# do_all — runs the whole chain 00..08 fail-fast.
# -----------------------------------------------------------------------------
do_all() {
  local entry name file
  forget_results
  for entry in "${CHAIN[@]}"; do
    name="${entry%%|*}"
    file="${entry##*|}"
    run_step "$name" "$file"
  done
  recap_ok "Full chain 00..08 completed."
}

# -----------------------------------------------------------------------------
# do_up — prepares the infra and launches BOTH profiles, without replaying the attacks.
#   Handy for manual inspection/demonstration before 'attacks'.
# -----------------------------------------------------------------------------
do_up() {
  run_step "Preflight (prerequisites)"                     "00-preflight.sh"
  run_step "Disposable Incus host (ring 1)"                "01-incus-host.sh"
  run_step "Build of the agent Docker image"                        "02-build.sh"
  run_step "Config permissions (root:root 0444/0555)"      "03-config-perms.sh"
  run_step "BARE profile launch + functional check"        "04-run-bare.sh"
  run_step "HARDENED profile launch + functional check"    "06-run-hardened.sh"
  recap_ok "Infra ready: BARE and HARDENED profiles launched."
}

# -----------------------------------------------------------------------------
# do_attacks — replays the attacks on both profiles then aggregates the table.
#   Assumes 'up' has already been run (containers present).
# -----------------------------------------------------------------------------
do_attacks() {
  forget_results
  run_step "Attacks against BARE (expected: SUCCEEDED)"    "05-attacks-bare.sh"
  run_step "Attacks against HARDENED (expected: BLOCKED)"  "07-attacks-hardened.sh"
  run_step "Results table (evidence/results.md)"           "08-results-table.sh"
  recap_ok "Attacks replayed. See evidence/results.md."
}

# -----------------------------------------------------------------------------
# do_down — teardown (stops/removes containers+networks; Incus optional).
# -----------------------------------------------------------------------------
do_down() {
  run_step "Teardown (cleanup)"                            "09-teardown.sh"
  recap_ok "Teardown completed."
}

# -----------------------------------------------------------------------------
# do_one <token> — runs a single step. Accepts:
#   - the full name     : 00-preflight.sh
#   - without extension : 00-preflight
#   - the num. prefix   : 00
# -----------------------------------------------------------------------------
do_one() {
  local token="$1"; shift || true
  local file=""
  # Tolerant resolution.
  if [[ -f "$STEPS_DIR/$token" ]]; then
    file="$token"
  elif [[ -f "$STEPS_DIR/$token.sh" ]]; then
    file="$token.sh"
  else
    # Search by numeric prefix (e.g.: "03" -> 03-config-perms.sh).
    local match
    match="$(find "$STEPS_DIR" -maxdepth 1 -type f -name "${token}*.sh" -printf '%f\n' 2>/dev/null | sort | head -n1)"
    [[ -n "$match" ]] && file="$match"
  fi
  [[ -z "$file" ]] && die "Unknown step: '$token' (see ./run.sh list)"
  run_step "Single step: $file" "$file" "$@"
}

# -----------------------------------------------------------------------------
# do_list — lists the available steps.
# -----------------------------------------------------------------------------
do_list() {
  section "Available steps"
  find "$STEPS_DIR" -maxdepth 1 -type f -name '*.sh' -printf '  %f\n' 2>/dev/null | sort
}

# -----------------------------------------------------------------------------
# recap_ok — readable final recap (also traced in run.log).
# -----------------------------------------------------------------------------
recap_ok() {
  section "RECAP"
  ok "$*"
  info "Central log   : $LAB_RUN_LOG"
  info "Results table : $LAB_EVIDENCE_DIR/results.md (after 08)"
}

# -----------------------------------------------------------------------------
# usage — usage help.
# -----------------------------------------------------------------------------
usage() {
  cat >&2 <<'EOF'
Usage: ./run.sh <command>

Main commands:
  all         Chains 00 -> 08 fail-fast (full chain, without teardown).
  up          Prepares the infra and launches BARE + HARDENED (00,01,02,03,04,06).
  attacks     Replays the BARE + HARDENED attacks then aggregates the table (05,07,08).
  down        Teardown (09): stops containers/networks; Incus optional.
  list        Lists the available steps.
  <step>      Runs a single step: e.g. "03", "03-config-perms" or the full .sh.

Useful environment variables:
  SKIP_INCUS=1   Does not provision the Incus host (ring 1).
  KEEP_INCUS=1   At teardown, keeps the Incus instance.
  NO_COLOR=1     Disables color.

Examples:
  SKIP_INCUS=1 ./run.sh all
  ./run.sh up && ./run.sh attacks
  ./run.sh 02-build
EOF
}

# -----------------------------------------------------------------------------
# Main dispatch.
# -----------------------------------------------------------------------------
main() {
  local cmd="${1:-}"; shift || true
  case "$cmd" in
    all)      do_all ;;
    up)       do_up ;;
    attacks)  do_attacks ;;
    down|clean) do_down ;;
    list)     do_list ;;
    ""|-h|--help|help) usage ;;
    *)        do_one "$cmd" "$@" ;;
  esac
}

main "$@"
