#!/usr/bin/env bash
# =============================================================================
# scripts/ssh-bridge.sh [address:port] — run on the machine that hosts Incus, after
# ./run.sh full-lab: forwards 127.0.0.1:2200 (by default) to the SSH server of the
# hardened container.
#
# `docker -p` cannot publish a port of an internal network, so an Incus proxy device
# makes both hops. The container address is fixed: the bridge survives re-creations.
# =============================================================================
set -euo pipefail

LISTEN="${1:-127.0.0.1:2200}"

incus config device remove lab-claude-host ssh >/dev/null 2>&1 || true
incus config device add lab-claude-host ssh proxy bind=host \
  listen="tcp:$LISTEN" connect=tcp:172.31.7.2:2222 >/dev/null
echo "ssh -p ${LISTEN##*:} agent@${LISTEN%:*}"
