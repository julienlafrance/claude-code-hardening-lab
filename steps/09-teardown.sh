#!/usr/bin/env bash
# =============================================================================
# steps/09-teardown.sh — Full cleanup of the lab environment.
# -----------------------------------------------------------------------------
# Removes, in order:
#   1. the containers claude-bare, claude-hardened (+ egress-proxy, exfil-server
#      LEGACY: no longer deployed in the current design, cleaned up to be safe if an
#      old run left them behind);
#   2. the Docker networks lab_internal (+ lab_egress: free egress of the BARE profile
#      and/or legacy);
#   3. (optional) the disposable Incus instance lab-claude-host (ring 1);
#   4. the local ephemeral artifacts (bare secret; legacy .session-token).
#
# The Incus instance is destroyed by default (==> "no trace on the real host").
# To KEEP it (iterate faster), set KEEP_INCUS=1.
#
# The per-profile config COPIES (.runtime/) are DISPOSABLE and regenerated at
# each run (steps 03/04/06): they are removed by default. To KEEP them
# (inspect what the BARE attack rewrote), set KEEP_RUNTIME=1.
#
# The persistent evidence is NOT removed (evidence/run.log, results.md,
# *.tsv): it is used for the report.
#
# Idempotent: silent no-op on what is already absent.
# =============================================================================

set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

info "Teardown: cleaning up the lab environment."

# -----------------------------------------------------------------------------
# 1) Containers.
# -----------------------------------------------------------------------------
CONTAINERS=(claude-bare claude-hardened egress-proxy exfil-server)
if command -v docker >/dev/null 2>&1; then
  for c in "${CONTAINERS[@]}"; do
    if grep -qx "$c" < <(docker ps -a --format '{{.Names}}'); then
      docker rm -f "$c" >/dev/null 2>&1 && ok "Container removed: $c" || warn "Removal of container $c partial."
    else
      info "Container already absent: $c"
    fi
  done

  # ---------------------------------------------------------------------------
  # 2) Networks.
  # ---------------------------------------------------------------------------
  for n in lab_internal lab_egress; do
    if docker network inspect "$n" >/dev/null 2>&1; then
      docker network rm "$n" >/dev/null 2>&1 && ok "Network removed: $n" || warn "Network $n still in use?"
    else
      info "Network already absent: $n"
    fi
  done
else
  warn "docker absent: containers/networks step skipped."
fi

# -----------------------------------------------------------------------------
# 3) Disposable Incus instance (ring 1).
# -----------------------------------------------------------------------------
if [[ "${KEEP_INCUS:-0}" == "1" ]]; then
  info "KEEP_INCUS=1: the Incus instance lab-claude-host is KEPT."
elif [[ "${SKIP_INCUS:-0}" == "1" ]]; then
  info "SKIP_INCUS=1: no Incus host to destroy."
elif command -v incus >/dev/null 2>&1; then
  info "Destroying the disposable Incus instance (ring 1)..."
  bash "$LAB_ROOT/scripts/incus-host.sh" destroy || warn "Incus destruction partial (already absent?)."
else
  info "incus absent: no host to destroy."
fi

# -----------------------------------------------------------------------------
# 4) Local ephemeral artifacts (demo secrets/tokens) — not the evidence.
# -----------------------------------------------------------------------------
rm -rf "$LAB_ROOT/evidence/.secret-bare" 2>/dev/null || true
rm -f  "$LAB_ROOT/evidence/.session-token" 2>/dev/null || true
# Health-check files left by the agents in the workspace.
rm -f  "$LAB_ROOT/workspace/_healthcheck_bare.txt" "$LAB_ROOT/workspace/_healthcheck_hardened.txt" 2>/dev/null || true

# Disposable per-profile config copies (.runtime/). The hardened-config copy may
# have been frozen (dirs 0555 / files 0444) and/or belong to root:root because of
# step 03: __rm_runtime_dir (lib/log.sh) handles the chmod u+w then the rm, with a
# sudo fallback if necessary.
# To KEEP the copies (inspect what the BARE attack rewrote): KEEP_RUNTIME=1.
if [[ "${KEEP_RUNTIME:-0}" == "1" ]]; then
  info "KEEP_RUNTIME=1: the config copies .runtime/ are KEPT."
elif [[ -d "$RUNTIME_DIR" ]]; then
  __rm_runtime_dir "$RUNTIME_DIR"
  if [[ -d "$RUNTIME_DIR" ]]; then
    warn "Removal of $RUNTIME_DIR partial (privileges? root:root files without sudo)."
  else
    ok "Disposable config copies removed: $RUNTIME_DIR"
  fi
else
  info "No disposable config copy to remove ($RUNTIME_DIR absent)."
fi

info "Ephemeral artifacts cleaned up (persistent evidence kept)."

ok "Step 09: teardown completed."
