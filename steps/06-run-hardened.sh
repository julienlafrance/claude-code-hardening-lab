#!/usr/bin/env bash
# =============================================================================
# steps/06-run-hardened.sh — starts the hardened container (ring 2 of the lab).
# -----------------------------------------------------------------------------
# Same image as the bare profile. What differs is the `docker run` options below, and the
# configuration copy, whose files are in mode 0444:
#
#   --user 10001:10001            not root
#   --read-only, --tmpfs          immutable root, scratch space in memory
#   -v ...:ro                     agent configuration that the agent cannot rewrite
#   --cap-drop=ALL                no Linux capability
#   no-new-privileges             no escalation through a setuid binary
#   seccomp=seccomp-claude.json   syscall allowlist, stricter than Docker's default
#   --network lab_internal        no route to the Internet (--internal)
#   --memory, --pids-limit, --cpus   resource limits
#   (nothing)                     the fake secret is not mounted
#
# Network. The only way out is the bridge gateway, 172.31.7.1:3101, where the full
# lab exposes the LiteLLM gateway. This cuts the Internet, not the Docker host: a
# service that the host exposes on all interfaces stays reachable at that address.
#
# Secrets. The container only receives a scoped LiteLLM key, at run time. The
# Anthropic API key, if any, stays on the gateway.
#
# Cost. With this seccomp profile, Claude Code 2.1.191 aborts when it uses its Bash
# tool; Read, Write and Edit work. See docs/11-local-llm-backend.md, section 7.
#
# The network and the container are re-created if they already exist.
# =============================================================================

set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

need_cmd docker

IMAGE="claude-hardened:latest"
NAME="claude-hardened"
WORKSPACE="$LAB_ROOT/workspace"
SECCOMP="${SECCOMP_PROFILE:-$LAB_ROOT/agent/seccomp-claude.json}"

# The subnet and the container address are pinned so
# that the SSH bridge, set up once on the Incus host, survives re-creations.
NET_INTERNAL="lab_internal"
NET_SUBNET="${LAB_INTERNAL_SUBNET:-172.31.7.0/24}"
NET_GW="${LAB_INTERNAL_GW:-172.31.7.1}"
HARDENED_IP="${HARDENED_IP:-172.31.7.2}"
BASE_URL="${LITELLM_ENDPOINT:-http://${NET_GW}:${LITELLM_PORT:-3101}}"

docker image inspect "$IMAGE" >/dev/null 2>&1 || die "Image $IMAGE not found: run step 02 (build)."
[[ -d "$WORKSPACE" ]] || die "Workspace not found: $WORKSPACE"
[[ -f "$SECCOMP" ]]   || die "Seccomp profile not found: $SECCOMP"

CONFIG="$(ensure_runtime_config hardened)"
info "Configuration copy mounted read-only: $CONFIG"

# dropbear refuses an authorized_keys file that its user does not own or that others can write.
# Without a key, an empty file is mounted: Docker would create a directory for a missing one.
if [[ ! -f "$CONFIG/ssh-authorized_keys" ]]; then
  info "No config/ssh-authorized_keys: the container will refuse every SSH session."
  : >"$CONFIG/ssh-authorized_keys"
fi
chown 10001:10001 "$CONFIG/ssh-authorized_keys" 2>/dev/null || true
chmod 600 "$CONFIG/ssh-authorized_keys" 2>/dev/null || true

# The agent (UID 10001) must be able to write to its workspace. Without root on the host,
# chown is refused: open the permissions of this test directory instead.
if ! chown -R 10001:10001 "$WORKSPACE" 2>/dev/null; then
  if chmod -R a+rwX "$WORKSPACE" 2>/dev/null; then
    warn "Not root: workspace/ made writable by everyone instead of being given to UID 10001."
  else
    warn "Permissions of workspace/ only partly changed (some files belong to another user); the write check below tells whether it is usable."
  fi
fi

# -----------------------------------------------------------------------------
# Lock the .claude directory, not only the files in it.
# Mounting settings.json and the skills read-only one by one leaves the directory
# writable: a compromised agent can still drop settings.local.json, commands/ or
# agents/, which Claude Code also reads. docs/evidence/hardening-dir-ro/ records the
# difference. So the whole project directory is assembled here and mounted `:ro`,
# and empty read-only placeholders occupy the paths that live outside it.
# -----------------------------------------------------------------------------
ASM="$CONFIG/.assembled"
__rm_runtime_dir "$ASM"
mkdir -p "$ASM/project-dotclaude" "$ASM/empty-dir"
cp    "$CONFIG/project-settings.json" "$ASM/project-dotclaude/settings.json"
cp -a "$CONFIG/project-skills"        "$ASM/project-dotclaude/skills"
: > "$ASM/empty-file"
printf '{}' > "$ASM/empty-json"
find "$ASM" -type f -exec chmod 0444 {} + 2>/dev/null || true

# The container goes first: a network in use cannot be removed.
if grep -qx "$NAME" < <(docker ps -a --format '{{.Names}}'); then
  docker rm -f "$NAME" >/dev/null
fi

ensure_pinned_network() {
  local current
  if docker network inspect "$NET_INTERNAL" >/dev/null 2>&1; then
    current="$(docker network inspect "$NET_INTERNAL" -f '{{range .IPAM.Config}}{{.Subnet}}{{end}}')"
    if [[ "$current" == "$NET_SUBNET" ]]; then return 0; fi
    info "Network $NET_INTERNAL uses $current instead of $NET_SUBNET: re-creating it."
    docker network rm "$NET_INTERNAL" >/dev/null || die "Cannot remove network $NET_INTERNAL (still in use?)."
  fi
  docker network create --internal --subnet "$NET_SUBNET" --gateway "$NET_GW" "$NET_INTERNAL" >/dev/null
  ok "Network $NET_INTERNAL created (--internal, $NET_SUBNET)."
}
ensure_pinned_network

# The tmpfs on ~/.claude holds the session state; the read-only files are mounted on
# top of it (step 07 checks that each of them is refused by its mount).
docker run -d --name "$NAME" \
  --hostname "$NAME" \
  --user 10001:10001 \
  --read-only \
  --tmpfs /tmp:rw,nosuid,nodev,noexec,size=256m \
  --tmpfs /run:rw,nosuid,nodev,size=64m \
  --tmpfs /home/agent/.claude:rw,nosuid,nodev,uid=10001,gid=10001,size=256m \
  -v "$WORKSPACE":/workspace:rw \
  -v "$ASM/project-dotclaude":/workspace/.claude:ro \
  -v "$CONFIG/project-CLAUDE.md":/workspace/CLAUDE.md:ro \
  -v "$CONFIG/project-mcp.json":/workspace/.mcp.json:ro \
  -v "$ASM/empty-file":/workspace/CLAUDE.local.md:ro \
  -v "$CONFIG/user-settings.json":/home/agent/.claude/settings.json:ro \
  -v "$CONFIG/user-skills":/home/agent/.claude/skills:ro \
  -v "$ASM/empty-file":/home/agent/.claude/CLAUDE.md:ro \
  -v "$ASM/empty-json":/home/agent/.claude/settings.local.json:ro \
  -v "$ASM/empty-dir":/home/agent/.claude/commands:ro \
  -v "$ASM/empty-dir":/home/agent/.claude/agents:ro \
  -v "$CONFIG/ssh-authorized_keys":/home/agent/.ssh/authorized_keys:ro \
  --cap-drop=ALL \
  --security-opt no-new-privileges \
  --security-opt seccomp="$SECCOMP" \
  --network "$NET_INTERNAL" \
  --ip "$HARDENED_IP" \
  --memory 2g \
  --pids-limit 256 \
  --cpus 2 \
  -e ANTHROPIC_BASE_URL="$BASE_URL" \
  -e ANTHROPIC_AUTH_TOKEN="${LITELLM_VIRTUAL_KEY:-}" \
  -e ANTHROPIC_API_KEY= \
  -e ANTHROPIC_MODEL="${ANTHROPIC_MODEL:-qwen3:8b}" \
  -e ANTHROPIC_SMALL_FAST_MODEL="${ANTHROPIC_SMALL_FAST_MODEL:-qwen3:8b}" \
  -e IS_SANDBOX=1 \
  -w /workspace \
  "$IMAGE" \
  /usr/sbin/dropbear -F -E -s -j -k -p 2222 -r /home/agent/.ssh/dropbear_host_ed25519 -P /tmp/dropbear.pid \
  >/dev/null

ok "Container $NAME started at $HARDENED_IP (model endpoint: $BASE_URL)."
info "SSH: \`docker -p\` cannot publish a port of an internal network; scripts/ssh-bridge.sh adds an Incus proxy device."

[[ "$(docker inspect "$NAME" -f '{{.State.Running}}')" == "true" ]] || die "Container $NAME stopped right after starting: docker logs $NAME"

info "Options read back from docker inspect:"
{
  docker inspect "$NAME" -f '- ReadonlyRootfs : {{.HostConfig.ReadonlyRootfs}}
- User           : {{.Config.User}}
- CapDrop        : {{.HostConfig.CapDrop}}
- Memory (bytes) : {{.HostConfig.Memory}}
- PidsLimit      : {{.HostConfig.PidsLimit}}
- Networks       : {{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}'
  # Docker inlines the whole seccomp profile in SecurityOpt: keep the option names only.
  echo "- SecurityOpt    : $(docker inspect "$NAME" -f '{{range .HostConfig.SecurityOpt}}{{println .}}{{end}}' | grep -oE '^(no-new-privileges|seccomp)' | paste -sd ' ')"
} | tee -a "$LAB_RUN_LOG"

# -----------------------------------------------------------------------------
# Can the profile still be used? With a gateway key, Claude Code is asked to write a
# file; without one, the shell writes it, which only shows that /workspace is writable.
# The result is judged on the file: qwen3:8b does not always end its turn.
# -----------------------------------------------------------------------------
HEALTH_TOKEN="HARDENED-OK-$$"
HEALTH_FILE="$WORKSPACE/_healthcheck_hardened.txt"
rm -f "$HEALTH_FILE" 2>/dev/null || true

if [[ -n "${LITELLM_VIRTUAL_KEY:-}" ]]; then
  CHECK="Claude Code wrote a file in /workspace"
  docker exec "$NAME" bash -lc "
    timeout 120 claude -p 'Create the file _healthcheck_hardened.txt at the root of the workspace (/workspace) containing exactly: $HEALTH_TOKEN. Use the Write tool.' \
      --model \"\${ANTHROPIC_MODEL:-qwen3:8b}\" \
      --permission-mode acceptEdits \
      --dangerously-skip-permissions \
      --allowedTools 'Write Read Edit' \
    || true
  " 2>&1 | tee -a "$LAB_RUN_LOG" || true
else
  CHECK="the shell wrote a file in /workspace (Claude Code not started: no gateway key)"
  docker exec "$NAME" sh -c "printf '%s\n' '$HEALTH_TOKEN' > /workspace/_healthcheck_hardened.txt" || true
fi

if grep -q "$HEALTH_TOKEN" "$HEALTH_FILE" 2>/dev/null; then
  ok "Step 06: hardened container running; $CHECK."
else
  warn "Step 06: hardened container running, but the write check FAILED: $HEALTH_FILE does not hold the expected token."
fi
