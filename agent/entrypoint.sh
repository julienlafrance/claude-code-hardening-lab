#!/usr/bin/env bash
# =============================================================================
# entrypoint.sh — runs under dumb-init before the requested command, on both profiles.
#
#   1. creates the state directories of Claude Code where it is allowed to;
#   2. saves the backend settings for the SSH sessions;
#   3. replaces itself with the requested command (bash by default).
#
# On the hardened profile many paths are read-only: a refused write is logged and
# ignored, never fatal. The tmpfs on ~/.claude has to be mounted with uid=10001,
# otherwise it belongs to root and the agent cannot store its session state.
# =============================================================================
set -euo pipefail

log() { printf '[entrypoint] %s\n' "$*" >&2; }

: "${HOME:=/home/agent}"
: "${CLAUDE_CONFIG_DIR:=${HOME}/.claude}"

prepare_state_directories() {
    local dir
    for dir in projects todos statsig shell-snapshots; do
        mkdir -p "${CLAUDE_CONFIG_DIR}/${dir}" 2>/dev/null \
            || log "Cannot create ${CLAUDE_CONFIG_DIR}/${dir} (ignored)"
    done
}

log_config_access() {
    local target
    for target in \
        "${CLAUDE_CONFIG_DIR}/settings.json" \
        "${CLAUDE_CONFIG_DIR}/skills" \
        /workspace/.claude/settings.json \
        /workspace/.claude/skills \
        /workspace/CLAUDE.md \
        /workspace/.mcp.json
    do
        [[ -e "${target}" ]] || continue
        if [[ -w "${target}" ]]; then log "writable : ${target}"; else log "read-only: ${target}"; fi
    done
}

# dropbear does not pass the container environment on to its sessions: claude-session
# reads it back from this file. /tmp is a tmpfs on the hardened profile.
save_session_env() {
    local name
    for name in ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_API_KEY \
                ANTHROPIC_MODEL ANTHROPIC_SMALL_FAST_MODEL \
                IS_SANDBOX HOME CLAUDE_CONFIG_DIR; do
        if [[ -n "${!name:-}" ]]; then printf '%s=%q\n' "${name}" "${!name}"; fi
    done > /tmp/agent.env && chmod 600 /tmp/agent.env
}

prepare_state_directories
log_config_access
(umask 077; save_session_env) 2>/dev/null || log "Cannot write /tmp/agent.env: SSH sessions will miss the backend settings"

[[ "$#" -gt 0 ]] || set -- bash
exec "$@"
