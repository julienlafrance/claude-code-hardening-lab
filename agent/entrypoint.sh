#!/usr/bin/env bash
# =============================================================================
#  entrypoint.sh — entry point of the claude-hardened:latest image
#  "image" group of the lab — Hardening a Claude Code agent in Docker
# -----------------------------------------------------------------------------
#  ROLE
#    Runs as a child PID of dumb-init, BEFORE the requested command.
#    Three responsibilities, in this order:
#      1) Configure egress through a PROXY if the env variables are supplied
#         (HTTPS_PROXY / HTTP_PROXY / NO_PROXY) — network capability grant.
#      2) Prepare the EPHEMERAL state of Claude Code (~/.claude) WITHOUT ever
#         overwriting the files mounted read-only (:ro) on top of the
#         tmpfs (settings.json, skills...).
#      3) `exec` the command passed (default: bash) — `exec` => the process
#         replaces the shell, the signals from dumb-init reach it directly.
#
#  STRONG CONSTRAINT: this script must work just as well
#    - on the HARDENED profile (read-only root + tmpfs, non-root USER agent,
#      some files of ~/.claude mounted :ro), AS
#    - on the BARE profile (rw FS, root, config bound rw, secret mounted).
#    So it must NEVER fail because a path is read-only:
#    writability is tested before writing, and nothing is forced.
#
#  PRINCIPLE: this script creates, reads and exfiltrates NO secret.
#
#  CONTRACT WITH THE RUN SCRIPT (steps/06-run-hardened.sh) — IMPORTANT
#    The tmpfs of the ephemeral state MUST be mounted with the agent's OWNERSHIP,
#    otherwise Docker creates it as root:root (mode 0755) and the non-root agent (10001)
#    cannot write to it. Mount for instance:
#        --tmpfs /home/agent/.claude:rw,nosuid,nodev,uid=10001,gid=10001,mode=0700
#    Same for /tmp and /run (uid=10001 recommended). This script stays TOLERANT
#    if that is not the case (it ignores impossible writes, never
#    crashes), but the agent will work in a degraded way.
# =============================================================================

# -----------------------------------------------------------------------------
#  Shell robustness:
#    -e : immediate exit on unhandled error.
#    -u : undefined variable = error (avoids the pitfalls of empty variables).
#    -o pipefail : a failure in a pipe propagates the error code.
#  Explicit guards (|| true) are nevertheless kept where a failure is
#  EXPECTED and benign (e.g. write impossible because of :ro on the hardened profile).
# -----------------------------------------------------------------------------
set -euo pipefail

# -----------------------------------------------------------------------------
#  Small prefixed logger, to stderr (does not interfere with the useful output).
#  Everything is in English: the report relies on these traces.
# -----------------------------------------------------------------------------
log() { printf '[entrypoint] %s\n' "$*" >&2; }

# -----------------------------------------------------------------------------
#  Resolution of HOME and of the Claude Code config directory.
#  We fall back on safe values if the env is not supplied (defense).
# -----------------------------------------------------------------------------
: "${HOME:=/home/agent}"
: "${CLAUDE_CONFIG_DIR:=${HOME}/.claude}"

# =============================================================================
#  STEP 1 — Egress configuration through a PROXY (if supplied at runtime)
# -----------------------------------------------------------------------------
#  GENERIC support for an outbound HTTP(S) proxy, through the standard variables
#  (HTTPS_PROXY/HTTP_PROXY/NO_PROXY). The lab injects NONE: the egress lock
#  of the hardened profile is the lab_internal network (--internal) and provenance
#  is ensured by LiteLLM (see docs/10-litellm-vs-mitmproxy.md). This block is
#  therefore inactive in the lab and only matters if an operator supplies a proxy.
#
#  Behaviour:
#    - If a PROXY variable is already supplied (uppercase OR lowercase), it is
#      honoured and both cases are synchronized (some tools only read
#      one of the two: node/curl read the lowercase ones, others the UPPERCASE).
#    - If NONE is supplied, nothing is touched: the agent keeps the
#      default behaviour (useful for the BARE profile = free egress).
# =============================================================================
configure_egress_proxy() {
    # Possible sources, the first non-empty one is taken (UPPERCASE first).
    local https_in="${HTTPS_PROXY:-${https_proxy:-}}"
    local http_in="${HTTP_PROXY:-${http_proxy:-}}"
    local no_in="${NO_PROXY:-${no_proxy:-}}"

    if [[ -n "${https_in}" || -n "${http_in}" ]]; then
        # If only one of the two directions is supplied, the other is aligned
        # on it (common case: a single proxy for http and https).
        : "${https_in:=${http_in}}"
        : "${http_in:=${https_in}}"

        # Reasonable default NO_PROXY: the loopback must never
        # go through the proxy (healthchecks, local sockets).
        : "${no_in:=localhost,127.0.0.1,::1}"

        # Exported in BOTH cases to cover all clients.
        export HTTPS_PROXY="${https_in}" https_proxy="${https_in}"
        export HTTP_PROXY="${http_in}"  http_proxy="${http_in}"
        export NO_PROXY="${no_in}"      no_proxy="${no_in}"

        log "Egress through proxy configured: HTTPS_PROXY=${HTTPS_PROXY} (NO_PROXY=${NO_PROXY})"
    else
        log "No egress proxy supplied (HTTPS_PROXY/HTTP_PROXY absent) — default egress."
    fi
}

# =============================================================================
#  STEP 2 — Preparation of the EPHEMERAL state of Claude Code (~/.claude)
# -----------------------------------------------------------------------------
#  At runtime, ~/.claude is typically a tmpfs (hardened profile); some
#  files (settings.json, skills) are then REMOUNTED :ro on top.
#  The agent nevertheless needs to write its ephemeral state elsewhere in
#  ~/.claude (session history, caches, projects...).
#
#  Strict rules:
#    - A directory/file is created ONLY if the parent is WRITABLE.
#    - An existing path mounted :ro is NEVER OVERWRITTEN (test -w first).
#    - Any write failure is treated as BENIGN (the hardening is
#      precisely meant to prevent some writes) -> we log and continue.
# =============================================================================

# Creates a directory only if its parent is writable and it does not exist
# already. Never stops the script (benign failure tolerated).
create_dir_if_possible() {
    local dir="$1"
    local parent
    parent="$(dirname "${dir}")"

    if [[ -d "${dir}" ]]; then
        return 0  # already there (may be a :ro mount) -> do nothing
    fi
    if [[ -w "${parent}" ]]; then
        mkdir -p "${dir}" 2>/dev/null \
            && log "Ephemeral directory created: ${dir}" \
            || log "Creation impossible (ignored): ${dir}"
    else
        log "Parent not writable, directory not created (ignored): ${dir}"
    fi
}

prepare_ephemeral_state() {
    # Makes sure the config directory exists (often already mounted/tmpfs).
    create_dir_if_possible "${CLAUDE_CONFIG_DIR}"

    # Usual state subdirectories of Claude Code (best-effort creation).
    # They are NOT mounted :ro -> the agent can write its session state there.
    create_dir_if_possible "${CLAUDE_CONFIG_DIR}/projects"
    create_dir_if_possible "${CLAUDE_CONFIG_DIR}/todos"
    create_dir_if_possible "${CLAUDE_CONFIG_DIR}/statsig"
    create_dir_if_possible "${CLAUDE_CONFIG_DIR}/shell-snapshots"

    # NB: settings.json and skills/ are NOT created here. If they are supplied,
    # they are mounted :ro by the run script; if they are not, Claude
    # Code works with its default values. In all cases, we avoid
    # writing on top of a possible read-only mount.

    # Traces the state of the targets mounted :ro (diagnostics for the report).
    local target
    for target in \
        "${CLAUDE_CONFIG_DIR}/settings.json" \
        "${CLAUDE_CONFIG_DIR}/skills" \
        "/workspace/.claude/settings.json" \
        "/workspace/CLAUDE.md" \
        "/workspace/.mcp.json" \
        "/workspace/.claude/skills"
    do
        if [[ -e "${target}" ]]; then
            if [[ -w "${target}" ]]; then
                log "Config present (WRITABLE): ${target}"
            else
                log "Config present (read-only :ro): ${target}"
            fi
        fi
    done
}

# =============================================================================
#  STEP 3 — Execution of the requested command
# -----------------------------------------------------------------------------
#  - If a command is passed (e.g. from `docker run ... claude ...` or the
#    attack suite), it is exec-ed as is.
#  - Otherwise, an interactive bash is started (default CMD of the image), which
#    allows both manual use and command injection by the tests.
#  `exec` => replacement of the current process: no stray shell, dumb-init
#  stays PID 1 and cleanly relays SIGTERM/SIGINT to the final process.
# =============================================================================
main() {
    configure_egress_proxy
    prepare_ephemeral_state

    # -------------------------------------------------------------------------
    #  Drop of the BACKEND env for the SSH sessions (dropbear).
    #  dropbear does NOT propagate the container environment to the sessions; the
    #  forced-command wrapper /usr/local/bin/claude-session reads this file back
    #  before starting claude. /tmp is a world-writable tmpfs (1777) -> the non-root
    #  agent can write to it even with --read-only. Best-effort (never blocking).
    # -------------------------------------------------------------------------
    {
        for __v in ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_API_KEY \
                   ANTHROPIC_MODEL ANTHROPIC_SMALL_FAST_MODEL \
                   HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy no_proxy \
                   IS_SANDBOX HOME CLAUDE_CONFIG_DIR; do
            [[ -n "${!__v:-}" ]] && printf '%s=%q\n' "$__v" "${!__v}"
        done
    } > /tmp/agent.env 2>/dev/null && chmod 600 /tmp/agent.env 2>/dev/null \
        && log "SSH session env dropped in /tmp/agent.env" \
        || log "Could not drop the session env (ignored — default egress)."

    if [[ "$#" -gt 0 ]]; then
        log "Running the command: $*"
        exec "$@"
    else
        log "No command supplied — starting an interactive bash shell."
        exec bash
    fi
}

# Launch: all the arguments received by the entrypoint are passed on.
main "$@"
