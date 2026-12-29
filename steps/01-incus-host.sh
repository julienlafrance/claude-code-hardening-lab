#!/usr/bin/env bash
# =============================================================================
# steps/01-incus-host.sh — Provisions the Incus DISPOSABLE HOST (ring 1).
# -----------------------------------------------------------------------------
# Delegates most of the work to scripts/incus-host.sh (create).
#
# OPTIONAL: if SKIP_INCUS=1 (or flag --skip-incus), this step is a successful
#   NO-OP. Use cases:
#     - the lab is already being run INSIDE the Incus host (local nested Docker);
#     - Incus is not installed / not wanted on the workstation.
#
# Idempotent: 'create' restarts cleanly if the instance exists.
# =============================================================================

set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

# Support for the --skip-incus flag in addition to the SKIP_INCUS variable.
for arg in "$@"; do
  case "$arg" in
    --skip-incus) SKIP_INCUS=1 ;;
  esac
done

if [[ "${SKIP_INCUS:-0}" == "1" ]]; then
  warn "SKIP_INCUS=1: ring 1 (disposable Incus host) is IGNORED."
  info "The Docker hardening (ring 2 — the subject of this lab) then runs directly on the current host."
  ok "Step 01 no-op (Incus skipped): OK."
  exit 0
fi

if ! command -v incus >/dev/null 2>&1; then
  warn "incus not found: unable to provision ring 1."
  warn "To continue on the current host, rerun with SKIP_INCUS=1."
  die "Incus required for step 01 (or set SKIP_INCUS=1)."
fi

info "Provisioning the disposable Incus host (ring 1)..."
# Delegated to the provisioning library (create is idempotent).
bash "$LAB_ROOT/scripts/incus-host.sh" create

ok "Step 01: disposable Incus host ready (nested Docker operational)."
