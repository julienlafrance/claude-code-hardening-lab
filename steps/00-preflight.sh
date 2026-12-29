#!/usr/bin/env bash
# =============================================================================
# steps/00-preflight.sh — checks the prerequisites and changes nothing.
# Docker and the files of the lab are required. The model gateway is optional.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

problems=0
problem() { err "$*"; problems=$((problems + 1)); }

if ! command -v docker >/dev/null 2>&1; then
  problem "docker not found."
elif ! docker info >/dev/null 2>&1; then
  problem "The Docker daemon does not answer (docker info failed)."
else
  ok "$(docker --version)"
fi

if [[ -z "${LITELLM_VIRTUAL_KEY:-}" ]]; then
  warn "No gateway key: Claude Code will not be started and the gateway check will be reported as not tested (docs/full-lab.md)."
else
  if curl -fsS -m 5 http://localhost:3101/health/liveliness >/dev/null 2>&1; then
    ok "Model gateway reachable on port 3101 of this machine."
  else
    warn "A gateway key is set, but no gateway answers on port 3101 of this machine."
  fi
fi

for path in agent/Dockerfile agent/seccomp-claude.json workspace \
  config/project-settings.json config/project-CLAUDE.md config/project-mcp.json config/project-skills \
  config/user-settings.json config/user-skills; do
  [[ -e "$LAB_ROOT/$path" ]] || problem "Missing: $path"
done

[[ "$problems" -eq 0 ]] || die "Preflight: $problems problem(s) to fix first."
ok "Preflight passed."
