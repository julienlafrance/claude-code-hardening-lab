#!/usr/bin/env bash
# =============================================================================
# scripts/ssh-bridge.sh — sets up the SSH BRIDGE (Incus proxy device) on the HOST side.
# -----------------------------------------------------------------------------
# TO BE RUN ON THE HOST, NOT in the instance: `incus config device` is
# a host-side command. Creates/updates an Incus proxy device that forwards:
#     the workstation:<SSH_HOST_PORT>  ->  <ip-of-the-hardened-container>:2222  (dropbear)
#
# Why this mechanism (and not docker -p / socat):
#   - the hardened agent is on the Docker network lab_internal (--internal) -> no
#     'docker -p' publication possible;
#   - a containerized socat relay crashes (SIGILL) in this Docker-in-Incus nesting.
#   The Incus proxy device, for its part, listens on the host and composes the TWO hops
#   (the workstation -> instance, then instance -> container) reliably.
#
# The hardened container now has a FIXED IP (172.31.7.2, see step 06): this bridge therefore
# has to be set up ONLY ONCE. It stays valid after each re-creation of the container
# (the IP no longer changes) -> the anti-persistence re-creation (scripts/recreate-daily.sh)
# does NOT need to set it up again and runs entirely in the instance.
# Variables: INSTANCE, NAME, SSH_HOST_PORT (defaults below).
# =============================================================================
set -euo pipefail

INSTANCE="${INSTANCE:-lab-claude-host}"
NAME="${NAME:-claude-hardened}"
SSH_HOST_PORT="${SSH_HOST_PORT:-2200}"   # 2222 is taken by Forgejo on the workstation
DEV="sshin"

command -v incus >/dev/null 2>&1 || { echo "incus not found (run on the host)"; exit 1; }

CIP="$(incus exec "$INSTANCE" -- docker inspect \
        -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$NAME" 2>/dev/null)"
[[ -n "$CIP" ]] || { echo "IP of the container '$NAME' not found — run step06 first."; exit 1; }

# (Re)sets up the device cleanly.
incus config device remove "$INSTANCE" "$DEV" >/dev/null 2>&1 || true
incus config device add "$INSTANCE" "$DEV" proxy \
  listen="tcp:0.0.0.0:${SSH_HOST_PORT}" connect="tcp:${CIP}:2222" bind=host

echo "SSH bridge OK: the workstation:${SSH_HOST_PORT} -> ${CIP}:2222 (dropbear of ${NAME})"
echo "From any machine: ssh -p ${SSH_HOST_PORT} agent@<host-ip>  (id_rsa key -> forced-command claude)"
