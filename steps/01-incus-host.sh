#!/usr/bin/env bash
# =============================================================================
# steps/01-incus-host.sh — creates the disposable Incus host (ring 1).
# Skipped with SKIP_INCUS=1, either to stay on the current machine or because the
# chain already runs inside that host.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

if [[ "${SKIP_INCUS:-0}" == "1" ]]; then
  info "SKIP_INCUS=1: the containers run directly on this host."
  exit 0
fi

need_cmd incus "Set SKIP_INCUS=1 to stay on the current host."
bash "$LAB_ROOT/scripts/incus-host.sh" create
