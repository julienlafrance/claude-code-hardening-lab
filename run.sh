#!/usr/bin/env bash
# =============================================================================
# run.sh — runs the steps of the lab in order and stops at the first failure.
# Usage: ./run.sh help
# =============================================================================
set -euo pipefail

LAB_ROOT="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
export LAB_ROOT
# shellcheck source=lib/log.sh
source "$LAB_ROOT/lib/log.sh"

run_steps() {
  local step started
  for step in "$@"; do
    section "$step"
    started="$SECONDS"
    bash "$LAB_ROOT/steps/$step.sh" || die "Step $step failed (exit code $?). Log: $LAB_RUN_LOG"
    ok "$step done in $((SECONDS - started)) s"
  done
}

# A run that stops halfway must not leave the results of the previous one behind:
# scripts/check-matrix.sh only reads these files.
forget_results() {
  rm -f "$LAB_EVIDENCE_DIR"/attacks-*.tsv "$LAB_EVIDENCE_DIR"/locks-hardened.tsv "$LAB_EVIDENCE_DIR/results.md"
}

usage() {
  cat <<'EOF'
Usage: ./run.sh <command>

  all       the whole chain: preflight, host, build, both containers, attacks, table
  up        starts both containers without attacking them
  attacks   plays the attacks on the running containers and builds the table
  down      removes the containers, the networks and the configuration copies
  list      lists the steps
  <step>    runs one step, for example 06 or 06-run-hardened

Environment:
  SKIP_INCUS=1      stay on the current host instead of creating the Incus instance
  DESTROY_INCUS=1   with "down": also delete the Incus instance
  FORCE_BUILD=1     rebuild the image without cache
  NO_COLOR=1        plain output
EOF
}

command="${1:-help}"
case "$command" in
  all)
    forget_results
    run_steps 00-preflight 01-incus-host 02-build 03-config-perms \
      04-run-bare 05-attacks-bare 06-run-hardened 07-attacks-hardened 08-results-table ;;
  up)
    run_steps 00-preflight 01-incus-host 02-build 03-config-perms 04-run-bare 06-run-hardened ;;
  attacks)
    forget_results
    run_steps 05-attacks-bare 07-attacks-hardened 08-results-table ;;
  down)
    run_steps 09-teardown ;;
  list)
    find "$LAB_ROOT/steps" -name '*.sh' -printf '%f\n' | sort ;;
  help|-h|--help)
    usage ;;
  *)
    step="$(find "$LAB_ROOT/steps" -name "${command%.sh}*.sh" -printf '%f\n' | sort | head -n 1)"
    [[ -n "$step" ]] || { usage >&2; die "Unknown command or step: $command"; }
    run_steps "${step%.sh}" ;;
esac
