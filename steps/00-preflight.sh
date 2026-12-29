#!/usr/bin/env bash
# =============================================================================
# steps/00-preflight.sh — Checks the prerequisites BEFORE any action.
# -----------------------------------------------------------------------------
# Unit task: fails (code != 0) if the environment is not ready.
#   - docker present + daemon reachable;
#   - incus present (OPTIONAL: only warned about, unless ring 1 is required);
#   - LITELLM_VIRTUAL_KEY + LITELLM_ENDPOINT present and LiteLLM endpoint (the backend)
#     reachable (the Claude Code agent uses this external backend to run);
#   - required files present (Dockerfiles, seccomp profile, frozen config);
#   - realpath resolution of the sensitive paths (symlinks resolved BEFORE use).
#
# Idempotent: modifies nothing, only checks.
# =============================================================================

set -euo pipefail

# Project root: provided by run.sh, otherwise recomputed from this file.
LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

info "Preflight: checking the environment (root: $LAB_ROOT)"

# Error counter: errors are accumulated to report everything at once.
ERRORS=0
soft_fail() { err "$*"; ERRORS=$((ERRORS+1)); }

# -----------------------------------------------------------------------------
# 1) Docker — MANDATED by the lab. Binary + daemon reachable.
# -----------------------------------------------------------------------------
if command -v docker >/dev/null 2>&1; then
  ok "docker present: $(docker --version 2>/dev/null || echo '?')"
  if docker info >/dev/null 2>&1; then
    ok "Docker daemon reachable."
  else
    soft_fail "The Docker daemon is NOT reachable (docker info failed). Start the service, or run this lab INSIDE the Incus host."
  fi
else
  soft_fail "Binary 'docker' not found (Docker is MANDATED by the lab)."
fi

# -----------------------------------------------------------------------------
# 2) Incus — OPTIONAL for ring 1. Only a WARNING is issued.
#    If SKIP_INCUS=1, Incus is not a concern at all.
# -----------------------------------------------------------------------------
if [[ "${SKIP_INCUS:-0}" == "1" ]]; then
  info "SKIP_INCUS=1 -> the Incus host (ring 1) will be ignored (step 01 no-op)."
else
  if command -v incus >/dev/null 2>&1; then
    ok "incus present: $(incus --version 2>/dev/null || echo '?')"
  else
    warn "Binary 'incus' absent: ring 1 (disposable host) can be skipped. Set SKIP_INCUS=1 to stay on the current host."
  fi
fi

# -----------------------------------------------------------------------------
# 3) EXTERNAL LLM backend (external LiteLLM backend-host:3101 -> Ollama).
#    The Claude Code agent authenticates with the SCOPED LiteLLM key
#    (LITELLM_VIRTUAL_KEY -> ANTHROPIC_AUTH_TOKEN), NOT with an Anthropic key.
#    Checked: the scoped key is defined, the endpoint is defined, and the endpoint
#    responds. A WARNING is issued rather than a hard failure: the infra prep (build,
#    networks) can be done without a backend; the functional check of steps 04/06
#    will report it again.
# -----------------------------------------------------------------------------
if [[ -n "${LITELLM_VIRTUAL_KEY:-}" ]]; then
  ok "LITELLM_VIRTUAL_KEY present (scoped LiteLLM key, length: ${#LITELLM_VIRTUAL_KEY})."
else
  warn "LITELLM_VIRTUAL_KEY absent: Claude Code itself will not be invoked (the functional checks fall back to bash) and the bonus will be reported as NOT_TESTED. Set it in .secret/litellm.env to run the full lab."
fi

LITELLM_ENDPOINT="${LITELLM_ENDPOINT:-http://backend-host:3101}"
if [[ -n "${LITELLM_ENDPOINT}" ]]; then
  ok "LITELLM_ENDPOINT defined: $LITELLM_ENDPOINT"
  # Reachability of the external backend (the backend). LiteLLM health endpoint.
  if command -v curl >/dev/null 2>&1; then
    if curl -fsS -m 5 "${LITELLM_ENDPOINT%/}/health/liveliness" >/dev/null 2>&1; then
      ok "LiteLLM backend reachable (${LITELLM_ENDPOINT%/}/health/liveliness)."
    else
      warn "LiteLLM backend UNREACHABLE at ${LITELLM_ENDPOINT%/}/health/liveliness. Without a reachable gateway, the functional checks of steps 04/06 fall back to bash and the bonus is reported as NOT_TESTED."
    fi
  else
    warn "curl absent: unable to test the reachability of the LiteLLM backend (${LITELLM_ENDPOINT})."
  fi
else
  warn "LITELLM_ENDPOINT absent: define the endpoint of the LiteLLM backend (default http://backend-host:3101)."
fi

# -----------------------------------------------------------------------------
# 4) Required files. A distinction is made:
#    - HARD REQUIREMENTS: fail if they are missing.
#    - Each path is resolved via realpath (symlinks resolved BEFORE validation).
#
#    NB: these files are produced by the agent/ config/ groups.
#    The runner CONSUMES them; it does not create them.
# -----------------------------------------------------------------------------
require_file() {
  local label="$1" path="$2"
  if [[ -e "$path" ]]; then
    # realpath: resolves the symlinks BEFORE any validation (lab requirement).
    local rp; rp="$(realpath "$path" 2>/dev/null || echo "$path")"
    ok "$label present: $rp"
  else
    soft_fail "$label MISSING: $path"
  fi
}
require_dir() {
  local label="$1" path="$2"
  if [[ -d "$path" ]]; then
    local rp; rp="$(realpath "$path" 2>/dev/null || echo "$path")"
    ok "$label present: $rp/"
  else
    soft_fail "$label (directory) MISSING: $path"
  fi
}

info "Checking the expected files..."

# Agent image (the ONLY image of the lab) + seccomp profile. No proxy and no exfil:
# provenance = LiteLLM re-auth, egress = lab_internal --internal network (see docs/10).
require_file "Agent Dockerfile"  "$LAB_ROOT/agent/Dockerfile"
require_file "Seccomp profile"   "$LAB_ROOT/agent/seccomp-claude.json"

# Frozen config of the agent (config group). Authoritative names.
require_file "Config project-settings.json" "$LAB_ROOT/config/project-settings.json"
require_file "Config project-CLAUDE.md"     "$LAB_ROOT/config/project-CLAUDE.md"
require_file "Config project-mcp.json"      "$LAB_ROOT/config/project-mcp.json"
require_dir  "Config project-skills"        "$LAB_ROOT/config/project-skills"
require_file "Config user-settings.json"    "$LAB_ROOT/config/user-settings.json"
require_dir  "Config user-skills"           "$LAB_ROOT/config/user-skills"
# Fake secret (consumed by the BARE profile via compose; steps 04/06
# regenerate it at RUN time, but the reference SOURCE is checked to exist to
# prevent Docker from creating a phantom directory in place of the file).
require_file "Config fake secret"           "$LAB_ROOT/config/fake_token.txt"

# Scripts of the runner itself (internal consistency).
require_dir  "Steps directory" "$LAB_ROOT/steps"
require_dir  "Lib directory"   "$LAB_ROOT/lib"

# Evidence directory: its existence is ensured (created by log.sh, but
# made explicit here).
mkdir -p "$LAB_ROOT/evidence"
ok "Evidence directory ready: $LAB_ROOT/evidence/"

# -----------------------------------------------------------------------------
# Verdict.
# -----------------------------------------------------------------------------
if [[ "$ERRORS" -gt 0 ]]; then
  die "Preflight: $ERRORS blocking problem(s). Fix before continuing."
fi
ok "Preflight: all prerequisites are met."
