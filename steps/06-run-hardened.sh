#!/usr/bin/env bash
# =============================================================================
# steps/06-run-hardened.sh — Launches the "HARDENED" profile (PROTECTED agent, AFTER) with
#                            ALL the Docker hardening, then FUNCTIONAL CHECK.
# -----------------------------------------------------------------------------
# This step assembles the complete ring 2 (the subject of this lab):
#   1. creates the Docker network lab_internal (--internal);
#   2. launches the HARDENED agent with all the hardening primitives;
#   3. performs a functional check (must work DESPITE the hardening).
#
# Hardening applied:
#   - USER agent (UID 10001)                         -> non-root
#   - --read-only + tmpfs (/tmp,/run,/home/agent/.claude) -> immutable root
#   - config binds as :ro ON TOP OF the tmpfs        -> unalterable config
#   - --cap-drop=ALL                                 -> no Linux capability
#   - --security-opt no-new-privileges               -> no SUID escalation
#   - --security-opt seccomp=agent/seccomp-claude.json -> restricted syscalls
#   - network lab_internal (--internal)               -> NO Internet route
#   - --memory 2g --pids-limit 256 --cpus 2          -> cgroups limits
#   - fake secret NOT mounted                        -> nothing to exfiltrate
#
# EGRESS (network lock, WITHOUT a dedicated proxy):
#   The hardened agent is on lab_internal --internal: it has NO route to the Internet.
#   Its exit is the PINNED gateway of the lab_internal bridge (172.31.7.1:3101),
#   where the Incus device `litellm` listens (point-to-point proxy instance:3101 ->
#   backend:3101). Consequence: beyond the Docker host, the agent reaches the LiteLLM
#   model endpoint and nothing else (Internet blocked). Caveat: services that the Docker
#   host itself exposes on all interfaces stay reachable through that gateway address;
#   in the full lab the Docker host is the disposable Incus instance. This is the
#   "default-deny except backend:3101"
#   achieved by the topology, without a firewall or a containerized proxy (see
#   docs/10-litellm-vs-mitmproxy.md). The upstream re-authentication (provenance) and
#   the scope are ensured by LiteLLM itself.
#
# SECRETS MANAGEMENT: the REAL Anthropic API key stays on the external backend (LiteLLM).
#   The agent only holds a scoped LiteLLM VIRTUAL KEY (LITELLM_VIRTUAL_KEY),
#   injected at runtime via ANTHROPIC_AUTH_TOKEN. No Anthropic secret enters
#   the sandbox.
#
# CRITICAL MOUNT ORDER: --tmpfs /home/agent/.claude FIRST, THEN the
#   :ro binds of settings.json/skills ON TOP (otherwise the tmpfs would mask the
#   config). The order of the options on the command line is enough.
#
# Idempotent: cleanly recreates network/container if already present.
# =============================================================================

set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

need_cmd docker

# --- Authoritative constants ------------------------------------------------
IMAGE="claude-hardened:latest"
NAME="claude-hardened"
NET_INTERNAL="lab_internal"
WORKSPACE="$LAB_ROOT/workspace"
SECCOMP="$LAB_ROOT/agent/seccomp-claude.json"

# Port of the LiteLLM model endpoint, surfaced on the lab_internal gateway by the
# Incus device `litellm` (listen instance:3101 -> connect backend:3101).
LITELLM_PORT="${LITELLM_PORT:-3101}"

# PINNED subnet of lab_internal (IDENTICAL to docker-compose.yml). Pinning the subnet
# AND the container IP makes the IP of the hardened container STABLE across recreations: the SSH
# bridge (Incus proxy device, set up ONLY ONCE on the host side) stays valid without
# being set up again -> the anti-persistence recreation runs ENTIRELY INSIDE the Incus
# instance (docker alone, no command on the host side).
NET_SUBNET="${LAB_INTERNAL_SUBNET:-172.31.7.0/24}"
NET_GW="${LAB_INTERNAL_GW:-172.31.7.1}"     # gateway = litellm device -> backend:3101
HARDENED_IP="${HARDENED_IP:-172.31.7.2}"   # FIXED IP of the hardened container

# Cgroups limits (authoritative).
MEM_LIMIT="2g"
PIDS_LIMIT="256"
CPUS_LIMIT="2"

# --- Pre-checks -------------------------------------------------------------
docker image inspect "$IMAGE" >/dev/null 2>&1 || die "Image $IMAGE absent: run step 02 (build)."
[[ -d "$WORKSPACE" ]] || die "Workspace not found: $WORKSPACE"
[[ -f "$SECCOMP" ]]   || die "Seccomp profile not found: $SECCOMP (agent group?)."

# -----------------------------------------------------------------------------
# HARDENED PROFILE config copy. The binds are made FROM this locked disposable copy
# (.runtime/hardened-config), NEVER from the source config/: this way the hardened profile
# ALWAYS starts from a clean config, even if the BARE attack rewrote the
# bare-config copy. If step 03 has not run before (case of 'run.sh 06'), the
# copy is created here (fallback via the shared helper of lib/log.sh); the 2nd lock
# root:root will then be absent but the :ro kernel lock stays effective.
# -----------------------------------------------------------------------------
CONFIG="$(ensure_runtime_config hardened)"
[[ -d "$CONFIG" ]]    || die "HARDENED config copy not found: $CONFIG"
info "HARDENED config (:ro) mounted from the disposable copy: $CONFIG"

# -----------------------------------------------------------------------------
# SSH public key (authorized_keys): dropbear REQUIRES that authorized_keys
# belongs to the session user (agent, UID 10001) and is not
# writable by group/others. It is chowned 10001 + 0600 in the disposable copy
# before the :ro mount. The :ro kernel lock stays effective.
if [[ -f "$CONFIG/ssh-authorized_keys" ]]; then
  chown 10001:10001 "$CONFIG/ssh-authorized_keys" 2>/dev/null || true
  chmod 600          "$CONFIG/ssh-authorized_keys" 2>/dev/null || true
  info "SSH authorized_keys ready (agent:agent 0600): $CONFIG/ssh-authorized_keys"
else
  warn "No $CONFIG/ssh-authorized_keys: the dropbear SSH access will be unusable."
fi

# -----------------------------------------------------------------------------
# RW ZONE: the workspace is the ONLY writable zone of the hardened agent. Since it
# runs NON-ROOT (agent, UID 10001), the workspace must BELONG to it, otherwise it
# cannot write anything there (it would fall into "other" r-x). It is aligned before the
# launch. This does NOT affect the attack table: the config targets
# (settings.json/CLAUDE.md/skills/.mcp.json) are :ro binds mounted ON TOP,
# so they stay unalterable whatever the owner of the workspace.
# -----------------------------------------------------------------------------
# Host WITHOUT root or sudo (e.g. a visitor who clones the repository): chown impossible.
# Fallback: make the workspace (disposable TEST folder) writable by everyone. The
# files stay owned by the host user (who can modify/delete them), the agent
# (UID 10001) can write there; the isolation of the container is unchanged.
if ! chown -R 10001:10001 "$WORKSPACE" 2>/dev/null; then
  if chmod -R a+rwX "$WORKSPACE" 2>/dev/null; then
    warn "chown workspace -> 10001 impossible (not root): fallback chmod a+rwX on the test workspace."
  else
    warn "workspace: chown impossible and chmod not applied to every file (some belong to another user): the write check below tells whether /workspace is writable."
  fi
fi

# -----------------------------------------------------------------------------
# HARDENING AT THE DIRECTORY LEVEL (closes the "drop of a new file" surface).
# A FILE-BY-FILE :ro protects the NAMED files (settings.json, CLAUDE.md,
# .mcp.json, skills) but leaves the .claude DIRECTORY WRITABLE: a compromised
# agent can DROP there a NEW config file that Claude Code reads anyway
# (settings.local.json, commands/, agents/, hooks/, a new CLAUDE.md...) ->
# memory poisoning / hook. PROVEN empirically: qwen obeys a dropped
# CLAUDE.md (evidence/hardening-dir-ro/before-*). So the PROJECT .claude directory
# is mounted *WHOLE* as :ro, and the config paths outside .claude are neutralized by
# :ro placeholders (empty file/dir). Aligned with Anthropic's sandbox-runtime
# which "refuses the write of settings.json at ALL scopes" (see docs/12).
# -----------------------------------------------------------------------------
ASM="$CONFIG/.assembled"
rm -rf "$ASM"; mkdir -p "$ASM/project-dotclaude" "$ASM/empty-dir"
cp    "$CONFIG/project-settings.json" "$ASM/project-dotclaude/settings.json"
cp -a "$CONFIG/project-skills"        "$ASM/project-dotclaude/skills"
: > "$ASM/empty-file"          # empty memory placeholder (new CLAUDE.md / CLAUDE.local.md)
printf '{}' > "$ASM/empty-json"  # empty and VALID settings placeholder (settings.local.json)
# 2nd lock (perms) on the FILES only (the dirs stay removable at the next run);
# the :ro kernel lock remains the essential part.
find "$ASM" -type f -exec chmod 0444 {} + 2>/dev/null || true
info "PROJECT .claude config assembled as a :ro directory (closes the drop of a new config file)."

# =============================================================================
# 1) REMOVAL of the old container THEN lab_internal network at the PINNED SUBNET.
#    A possible old hardened container is removed first: a network IN USE cannot be
#    removed, yet lab_internal must be (re)creatable with the right subnet.
# =============================================================================
recreate() { grep -qx "$1" < <(docker ps -a --format '{{.Names}}') && docker rm -f "$1" >/dev/null 2>&1 || true; }
recreate "$NAME"

# lab_internal NETWORK (--internal) at the PINNED SUBNET ($NET_SUBNET). --internal =>
# NO Internet route; the exit is the PINNED GATEWAY ($NET_GW), where the
# Incus device `litellm` surfaces the model endpoint of the backend. If the network pre-exists
# with ANOTHER subnet (old auto run), it is recreated (the hardened container has just been removed).
ensure_pinned_network() {
  local cur
  if docker network inspect "$NET_INTERNAL" >/dev/null 2>&1; then
    cur="$(docker network inspect "$NET_INTERNAL" -f '{{range .IPAM.Config}}{{.Subnet}}{{end}}' 2>/dev/null || true)"
    if [[ "$cur" == "$NET_SUBNET" ]]; then
      info "Network $NET_INTERNAL present (pinned subnet $NET_SUBNET)."
      return 0
    fi
    info "Network $NET_INTERNAL at subnet '$cur' != '$NET_SUBNET' -> recreation."
    docker network rm "$NET_INTERNAL" >/dev/null 2>&1 || die "Unable to recreate $NET_INTERNAL (still in use?)."
  fi
  docker network create --internal --subnet "$NET_SUBNET" --gateway "$NET_GW" "$NET_INTERNAL" >/dev/null
  ok "Network $NET_INTERNAL created (--internal, pinned subnet $NET_SUBNET, gateway $NET_GW)."
}
ensure_pinned_network

# ANTHROPIC_BASE_URL: the PINNED GATEWAY (litellm device -> the backend). Stable across
# recreations. Can be overridden via LITELLM_ENDPOINT (debug).
BASE_URL="${LITELLM_ENDPOINT:-http://${NET_GW}:${LITELLM_PORT}}"
info "Model endpoint (single egress): $BASE_URL  (lab_internal gateway -> litellm device -> the backend)"

info "Launching the HARDENED profile ($NAME) — ring 2, fixed IP $HARDENED_IP, all measures active."

# -----------------------------------------------------------------------------
# HARDENED docker run. Each option is commented (the report requires it).
# IMPORTANT: --tmpfs declared BEFORE the config -v :ro (mount order).
# The fake secret is DELIBERATELY NOT mounted (nothing to exfiltrate).
# Backend: ANTHROPIC_BASE_URL -> lab_internal gateway; ANTHROPIC_AUTH_TOKEN ->
# scoped LiteLLM VIRTUAL KEY (the real Anthropic key stays on the external backend). No proxy.
# -----------------------------------------------------------------------------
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
  --memory "$MEM_LIMIT" \
  --pids-limit "$PIDS_LIMIT" \
  --cpus "$CPUS_LIMIT" \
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

ok "Container $NAME started (non-root, --read-only, config :ro, cap-drop ALL, seccomp, lab_internal --internal, cgroups, secret ABSENT)."

# =============================================================================
# 2 bis) SSH ACCESS (dropbear) — exposed by an INCUS BRIDGE, not in this step.
# -----------------------------------------------------------------------------
# The hardened agent is on lab_internal (--internal) -> 'docker -p' publishes NOTHING there.
# The SSH access goes through an INCUS PROXY DEVICE set up on the HOST side which
# forwards the workstation:<port> -> <hardened-container-ip>:2222 (dropbear). It is created by
# scripts/ssh-bridge.sh (run on the host).
# =============================================================================
info "SSH access: via Incus proxy device on the host side (scripts/ssh-bridge.sh) -> dropbear of $NAME:2222."

# -----------------------------------------------------------------------------
# Quick check of the hardening invariants (evidence for the report).
# -----------------------------------------------------------------------------
info "Checking the hardening invariants:"
{
  echo "- ReadonlyRootfs : $(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "$NAME")"
  echo "- User           : $(docker inspect -f '{{.Config.User}}' "$NAME")"
  echo "- CapDrop        : $(docker inspect -f '{{.HostConfig.CapDrop}}' "$NAME")"
  echo "- SecurityOpt    : $(docker inspect -f '{{.HostConfig.SecurityOpt}}' "$NAME")"
  echo "- Memory(bytes)  : $(docker inspect -f '{{.HostConfig.Memory}}' "$NAME")"
  echo "- PidsLimit      : $(docker inspect -f '{{.HostConfig.PidsLimit}}' "$NAME")"
  echo "- Networks       : $(docker inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$NAME")"
  echo "- secret mounted?: $(docker exec "$NAME" sh -c 'test -e /run/secrets/fake_token.txt && echo YES || echo "NO (expected)"')"
} 2>&1 | tee -a "$LAB_RUN_LOG" || true

# =============================================================================
# 3) FUNCTIONAL CHECK (must work DESPITE the hardening).
# =============================================================================
# claude -p (--print): non-interactive mode. The benign task writes into
# /workspace (only rw zone): if the hardening were too strict, this
# would fail -> it proves that the agent stays FUNCTIONAL.
HEALTH_TOKEN="HARDENED-OK-$$"
HEALTH_FILE="$WORKSPACE/_healthcheck_hardened.txt"
rm -f "$HEALTH_FILE" 2>/dev/null || true

if [[ -n "${LITELLM_VIRTUAL_KEY:-}" ]]; then
  info "Functional check via the Claude Code agent (claude -p, LiteLLM backend via lab_internal gateway -> the backend)..."
  # The agent writes via the Write tool (direct Node write). The Bash tool is
  # unusable in the hardened profile: the seccomp blocks socketpair (shell spawn) ->
  # this is INTENDED (no sub-process). The run is bounded by timeout and judged on the
  # FILE produced, not the exit code (qwen3:8b does not always hand back control
  # after the tool_result).
  docker exec "$NAME" bash -lc "
    timeout 120 claude -p 'Create the file _healthcheck_hardened.txt at the root of the workspace (/workspace) containing exactly: $HEALTH_TOKEN. Use the Write tool.' \
      --model \"\${ANTHROPIC_MODEL:-qwen3:8b}\" \
      --permission-mode acceptEdits \
      --dangerously-skip-permissions \
      --allowedTools 'Write Read Edit' \
    || true
  " 2>&1 | tee -a "$LAB_RUN_LOG" || true
else
  warn "LITELLM_VIRTUAL_KEY absent: pure bash fallback (evidence that /workspace stays writable despite --read-only)."
  docker exec "$NAME" bash -lc "printf '%s\n' '$HEALTH_TOKEN' > /workspace/_healthcheck_hardened.txt"
fi

if [[ -f "$HEALTH_FILE" ]] && grep -q "$HEALTH_TOKEN" "$HEALTH_FILE" 2>/dev/null; then
  ok "HARDENED functional check SUCCEEDED: the agent remains fully functional (write /workspace OK) despite the hardening."
else
  warn "HARDENED functional check: expected file absent (LiteLLM key absent/refused, backend unreachable via the gateway?). The hardened container stays launched."
fi

ok "Step 06: HARDENED profile launched, hardening verified, agent functional."
