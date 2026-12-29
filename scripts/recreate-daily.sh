#!/usr/bin/env bash
# =============================================================================
# scripts/recreate-daily.sh — destroys and re-creates the hardened container.
# In the full lab it runs inside the Incus instance; scripts/systemd/ schedules it.
#
# What disappears: the processes and everything in the tmpfs (/tmp, /run and the
# session state in ~/.claude). The configuration is mounted again from a new copy.
# What survives: /workspace, a directory of the host, with any file left in it.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

need_cmd docker
MARKER=/home/agent/.claude/_before_recreation

docker exec claude-hardened touch "$MARKER" 2>/dev/null || warn "The container was not running: no marker written."
bash "$LAB_ROOT/steps/03-config-perms.sh" hardened
bash "$LAB_ROOT/steps/06-run-hardened.sh"
if docker exec claude-hardened test -e "$MARKER"; then die "$MARKER survived the re-creation."; fi
ok "claude-hardened re-created: $MARKER is gone."
