#!/usr/bin/env bash
# =============================================================================
# steps/02-build.sh — builds claude-hardened:latest, the image of both containers.
# FORCE_BUILD=1 rebuilds it without cache.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

need_cmd docker
IMAGE="claude-hardened:latest"

options=()
[[ "${FORCE_BUILD:-0}" != "1" ]] || options=(--no-cache --pull)

docker build ${options[@]+"${options[@]}"} -t "$IMAGE" -f "$LAB_ROOT/agent/Dockerfile" "$LAB_ROOT/agent"
ok "Image $IMAGE built."
