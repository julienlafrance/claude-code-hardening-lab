#!/usr/bin/env bash
# =============================================================================
# steps/09-teardown.sh — removes the containers, the networks and the temporary
# files. The evidence and the image are kept.
#
# The Incus instance is kept too, unless DESTROY_INCUS=1.
# KEEP_RUNTIME=1 keeps the configuration copies, to see what the attacks rewrote.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

need_cmd docker

for name in claude-bare claude-hardened; do
  if grep -qx "$name" < <(docker ps -a --format '{{.Names}}'); then
    docker rm -f "$name" >/dev/null
    ok "Container removed: $name"
  fi
done

if docker network inspect lab_internal >/dev/null 2>&1; then
  if docker network rm lab_internal >/dev/null; then ok "Network removed: lab_internal"; else warn "Network lab_internal is still in use."; fi
fi

rm -f "$LAB_ROOT/workspace/_healthcheck_bare.txt" "$LAB_ROOT/workspace/_healthcheck_hardened.txt" 2>/dev/null \
  || warn "Some health-check files belong to another user and stay in workspace/."

if [[ "${KEEP_RUNTIME:-0}" != "1" ]]; then
  __rm_runtime_dir "$RUNTIME_DIR"
  [[ ! -d "$RUNTIME_DIR" ]] || warn "$RUNTIME_DIR could not be removed completely (files owned by root)."
fi

if [[ "${DESTROY_INCUS:-0}" == "1" ]]; then
  bash "$LAB_ROOT/scripts/incus-host.sh" destroy
elif command -v incus >/dev/null 2>&1 && incus info lab-claude-host >/dev/null 2>&1; then
  info "The Incus instance lab-claude-host is kept. DESTROY_INCUS=1 deletes it."
fi
