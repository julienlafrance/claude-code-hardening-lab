#!/usr/bin/env bash
# =============================================================================
# scripts/recreate-daily.sh — destroys and re-creates the hardened container.
# Runs inside the Incus instance; scripts/systemd/ schedules it every 24 h.
# -----------------------------------------------------------------------------
# What disappears: the processes and everything in the tmpfs (/tmp, /run and the
# session state in ~/.claude). The configuration is mounted again from a new copy.
# What survives: /workspace, a directory of the host, with any file left in it.
#
# A marker is written in ~/.claude before, and must be gone after.
# The address of the container is fixed, so the SSH bridge does not need to be redone.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
NAME="${NAME:-claude-hardened}"
PROBE="/home/agent/.claude/PERSIST_PROBE"        # marker in the runtime area (tmpfs)
LOG="$LAB_ROOT/evidence/recreate.log"
mkdir -p "$LAB_ROOT/evidence"

command -v docker >/dev/null 2>&1 || { echo "docker not found — this script runs inside the Incus instance."; exit 1; }

ts()  { date '+%Y-%m-%dT%H:%M:%S%z'; }
log() { local m; m="$(ts) [recreate] $*"; printf '%s\n' "$m"; printf '%s\n' "$m" >>"$LOG" 2>/dev/null || true; }

log "=== Anti-persistence re-creation of '$NAME' (in the Incus instance) ==="

# Marker
MARK="foothold-$(ts)"
if grep -qx "$NAME" < <(docker ps --format '{{.Names}}'); then
  if docker exec "$NAME" sh -c "printf '%s\n' '$MARK' > '$PROBE'" >/dev/null 2>&1; then
    log "persistence marker planted in $PROBE (tmpfs runtime state) = $MARK"
  else
    log "could not plant the marker (runtime area not writable?) — carrying on."
  fi
else
  log "hardened container not started: OFFLINE re-creation (no marker to plant)."
fi

# Destruction
docker rm -f "$NAME" >/dev/null 2>&1 || true
log "container $NAME destroyed."

# New configuration copy, then restart
if bash "$LAB_ROOT/steps/03-config-perms.sh" hardened >/dev/null 2>&1; then
  log "hardened config regenerated and re-frozen (fresh copy root:root 0444/0555; BARE untouched)."
else
  log "WARNING: step 03 (config-perms) reported an error — trying the restart."
fi
if bash "$LAB_ROOT/steps/06-run-hardened.sh" >/dev/null 2>&1; then
  log "hardened container re-created (non-root, --read-only, fresh :ro config, new tmpfs, fixed IP 172.31.7.2)."
else
  log "FAILURE: step 06 (run-hardened) did not restart the container."; exit 1
fi

# Check
if docker exec "$NAME" sh -c "test -e '$PROBE'" >/dev/null 2>&1; then
  log "!! anti-persistence FAILURE: $PROBE STILL PRESENT after re-creation."
  exit 2
else
  log "OK anti-persistence: $PROBE ABSENT after re-creation (runtime state wiped)."
fi

log "=== Re-creation completed successfully (no host-side action). ==="
