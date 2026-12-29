#!/usr/bin/env bash
# =============================================================================
# scripts/ssh-bridge.sh — run once on the Incus host: forwards a port of the host to
# the SSH server of the hardened container.
#
# `docker -p` cannot publish a port of an internal network, so an Incus proxy device
# makes both hops. The container address is fixed: the bridge survives re-creations.
# Variables: INSTANCE, NAME, SSH_HOST_PORT.
# =============================================================================
set -euo pipefail

INSTANCE="${INSTANCE:-lab-claude-host}"
NAME="${NAME:-claude-hardened}"
SSH_HOST_PORT="${SSH_HOST_PORT:-2200}"
DEV="sshin"

command -v incus >/dev/null 2>&1 || { echo "incus not found (run on the host)"; exit 1; }

CIP="$(incus exec "$INSTANCE" -- docker inspect \
        -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$NAME" 2>/dev/null)"
[[ -n "$CIP" ]] || { echo "IP of the container '$NAME' not found — run step06 first."; exit 1; }

incus config device remove "$INSTANCE" "$DEV" >/dev/null 2>&1 || true
incus config device add "$INSTANCE" "$DEV" proxy \
  listen="tcp:0.0.0.0:${SSH_HOST_PORT}" connect="tcp:${CIP}:2222" bind=host

echo "SSH bridge OK: the workstation:${SSH_HOST_PORT} -> ${CIP}:2222 (dropbear of ${NAME})"
echo "From any machine: ssh -p ${SSH_HOST_PORT} agent@<host-ip>"
