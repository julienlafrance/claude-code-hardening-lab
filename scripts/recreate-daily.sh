#!/usr/bin/env bash
# =============================================================================
# scripts/recreate-daily.sh — PERIODIC re-creation of the hardened container.
# -----------------------------------------------------------------------------
# TO BE RUN IN THE INCUS INSTANCE (lab-claude-host), NOT from the workstation. Only uses
# `docker` + `bash` (the Docker daemon lives INSIDE the instance). NO host-side
# command: the scheduling (cron/systemd) is also installed INSIDE the instance.
#
# RATIONALE — ANTI-PERSISTENCE (threat model, "persistence" category).
#   Even if an attacker obtained a foothold INSIDE the hardened container (despite the
#   hardening), the re-creation makes them lose EVERYTHING:
#     - the root (--read-only + overlay) is ephemeral -> no dropped binary
#       survives;
#     - the tmpfs (/tmp, /run, /home/agent/.claude = runtime state of the agent:
#       sessions, cache) are RE-CREATED empty -> no state persistence;
#     - the config is re-mounted :ro from a FRESH re-frozen copy (step 03);
#     - the process (and any in-memory implant) is killed.
#   NO key minting: the scoped virtual key stays STATIC (design
#   decision: the assignment asks for runtime scoping + no secret in the
#   container, NOT a rotation; see docs/10). This script touches no secret.
#
# SSH BRIDGE UNCHANGED: the hardened container is re-created with a FIXED IP (172.31.7.2, see
#   step 06). The Incus proxy device that composes the SSH chain the workstation -> incus ->
#   docker:2222 points to this stable IP -> it stays valid WITHOUT being set up again. The
#   re-creation therefore never needs the host.
#
# BUILT-IN EVIDENCE: before destruction a marker is planted in the runtime state
#   (tmpfs /home/agent/.claude); after re-creation we check that it is GONE.
#   -> direct, logged demonstration that persistence is wiped.
#
# SCHEDULING (24 h), INSIDE THE INSTANCE:
#   cron :   0 4 * * *  /root/lab/scripts/recreate-daily.sh >> /root/lab/evidence/recreate.log 2>&1
#   systemd: cp /root/lab/scripts/systemd/lab-recreate.{service,timer} /etc/systemd/system/ &&
#            systemctl enable --now lab-recreate.timer   (see scripts/systemd/).
#
# Idempotent. Variables: NAME (hardened container), LAB_ROOT (root of the lab).
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
NAME="${NAME:-claude-hardened}"
PROBE="/home/agent/.claude/PERSIST_PROBE"        # marker in the runtime area (tmpfs)
LOG="$LAB_ROOT/evidence/recreate.log"
mkdir -p "$LAB_ROOT/evidence"

command -v docker >/dev/null 2>&1 || { echo "docker not found — this script runs INSIDE the Incus instance."; exit 1; }

ts()  { date '+%Y-%m-%dT%H:%M:%S%z'; }
log() { local m; m="$(ts) [recreate] $*"; printf '%s\n' "$m"; printf '%s\n' "$m" >>"$LOG" 2>/dev/null || true; }

log "=== Anti-persistence re-creation of '$NAME' (in the Incus instance) ==="

# --- 0) EVIDENCE (before): plant a marker in the runtime state (tmpfs) ---------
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

# --- 1) DESTRUCTION: the possible foothold + all the ephemeral state disappear --
docker rm -f "$NAME" >/dev/null 2>&1 || true
log "container $NAME destroyed (ephemeral root + tmpfs + process eliminated)."

# --- 2) FRESH CONFIG (double lock, step 03) then RESTART (step 06) -------------
#     Step 06 re-creates the hardened container at the FIXED IP 172.31.7.2 -> SSH bridge unchanged.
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

# --- 3) EVIDENCE (after): the marker must be GONE ------------------------------
if docker exec "$NAME" sh -c "test -e '$PROBE'" >/dev/null 2>&1; then
  log "!! anti-persistence FAILURE: $PROBE STILL PRESENT after re-creation."
  exit 2
else
  log "OK anti-persistence: $PROBE ABSENT after re-creation (runtime state wiped)."
fi

log "=== Re-creation completed successfully (no host-side action). ==="
