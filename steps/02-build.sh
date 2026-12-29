#!/usr/bin/env bash
# =============================================================================
# steps/02-build.sh — Builds the Docker image of the agent.
# -----------------------------------------------------------------------------
#   - claude-hardened:latest   (agent/Dockerfile)   -> the Claude Code agent
#
# ONLY ONE image is needed for the sandbox. The partitioning, the network
# isolation and the egress cut-off are obtained by the RUNTIME (steps 03/06:
# --read-only, :ro binds, --internal, cgroups), not by infra images.
# In particular, NO dedicated MITM proxy is deployed: the upstream
# re-authentication (provenance) is carried by the external LiteLLM gateway and the egress
# cut-off by the `lab_internal --internal` network (see docs/10-litellm-vs-mitmproxy.md).
#
# SECURITY RULE: no secret must enter the image LAYERS
#   (the fake secrets are injected at RUN time, never at build time). So NO
#   secret --build-arg is passed here.
#
# Idempotent: Docker reuses its cache; a rebuild can be forced via FORCE_BUILD=1.
# =============================================================================

set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

need_cmd docker "Docker is MANDATED by the lab."

# Option: rebuild without cache.
BUILD_OPTS=()
if [[ "${FORCE_BUILD:-0}" == "1" ]]; then
  warn "FORCE_BUILD=1: rebuild without cache (--no-cache --pull)."
  BUILD_OPTS+=(--no-cache --pull)
fi

# -----------------------------------------------------------------------------
# build_image <tag> <context> <dockerfile>
#   Builds an image and then checks that it is present.
# -----------------------------------------------------------------------------
build_image() {
  local tag="$1" ctx="$2" dockerfile="$3"

  [[ -f "$dockerfile" ]] || die "Dockerfile not found: $dockerfile (responsible group not finished?)"

  info "Building the image '$tag' (context: $ctx)..."
  # The verbose output is sent to the central log while still being shown.
  if docker build "${BUILD_OPTS[@]}" -t "$tag" -f "$dockerfile" "$ctx" 2>&1 | tee -a "$LAB_RUN_LOG"; then
    : # The pipe succeeded overall; revalidated via inspect below.
  fi

  # Robust check that the image is present (independent of the pipe/tee).
  if docker image inspect "$tag" >/dev/null 2>&1; then
    ok "Image built and present: $tag"
  else
    die "Build of the image failed: $tag"
  fi
}

# -----------------------------------------------------------------------------
# Build of the agent image. The build context is agent/; the
# Dockerfile is expected there.
# -----------------------------------------------------------------------------
build_image "claude-hardened:latest" "$LAB_ROOT/agent"  "$LAB_ROOT/agent/Dockerfile"
# NB: NO "home-made" exfil target and no infra proxy. An exfil target
# represents a THIRD-PARTY server controlled by the attacker: by definition OUTSIDE
# our perimeter. The defense is PROVEN by the BLOCKING (foreign key -> 401
# LiteLLM; direct `api.anthropic.com` -> unreachable via `--internal`), not by
# a server that receives. -> 1 image: the agent.

# -----------------------------------------------------------------------------
# Recap of the image present (evidence for the report).
# -----------------------------------------------------------------------------
info "Lab image present:"
docker images --format '  {{.Repository}}:{{.Tag}}  ({{.Size}})' \
  claude-hardened 2>/dev/null | tee -a "$LAB_RUN_LOG" || true

ok "Step 02: the agent image is built."
