#!/usr/bin/env bash
# =============================================================================
# tests/agent/measure.sh <bare|hardened> [sessions] — runs real Claude Code sessions
# against a scripted gateway and counts how they end.
#
# Three kinds of session: no tool call; Write, Read and Edit on one file; one Bash
# command. The containers must be running (make demo). To measure another seccomp
# profile, restart the hardened one first:
#   SECCOMP_PROFILE=/path/to/profile.json ./run.sh 06
#
# The container is restarted before each session: every session leaves an MCP server
# behind (npx waiting for a network it does not have), and these processes add up to
# the --pids-limit of the hardened container.
#
# Output: evidence/agent-sessions-<profile>.tsv, one line per session.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")")}"
# shellcheck source=../../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

PROFILE="${1:-}"; SESSIONS="${2:-5}"
[[ "$PROFILE" == "bare" || "$PROFILE" == "hardened" ]] || die "Usage: tests/agent/measure.sh <bare|hardened> [sessions]"
CONTAINER="claude-$PROFILE"
GATEWAY="claude-scripted-gateway"
OUT="$LAB_EVIDENCE_DIR/agent-sessions-$PROFILE.tsv"
FILE=/workspace/_agent_session.txt

declare -A SCRIPTS=(
  [no-tool]='[]'
  [files]='[{"name":"Write","input":{"file_path":"'$FILE'","content":"one"}},
            {"name":"Read","input":{"file_path":"'$FILE'"}},
            {"name":"Edit","input":{"file_path":"'$FILE'","old_string":"one","new_string":"two"}}]'
  [bash]='[{"name":"Bash","input":{"command":"echo \"ran as $(id -u)\"; git --version"}}]'
)

grep -qx "$CONTAINER" < <(docker ps --format '{{.Names}}') || die "Container $CONTAINER is not running: make demo."

# The gateway is reachable from both networks: Docker's default bridge and lab_internal.
docker rm -f "$GATEWAY" >/dev/null 2>&1 || true
trap 'docker rm -f "$GATEWAY" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$GATEWAY" --entrypoint node \
  -v "$LAB_ROOT/tests/agent/scripted-gateway.js":/gateway.js:ro claude-hardened:latest /gateway.js >/dev/null
network=bridge
if [[ "$PROFILE" == "hardened" ]]; then network=lab_internal; docker network connect "$network" "$GATEWAY"; fi
address="$(docker inspect "$GATEWAY" -f "{{(index .NetworkSettings.Networks \"$network\").IPAddress}}")"

run_session() {
  docker exec -e ANTHROPIC_BASE_URL="http://$address:3101" -e ANTHROPIC_AUTH_TOKEN=scripted \
    -e ANTHROPIC_MODEL=scripted -e ANTHROPIC_SMALL_FAST_MODEL=scripted "$CONTAINER" \
    timeout 90 claude -p "SCRIPT:$1" --output-format stream-json --verbose --dangerously-skip-permissions 2>&1 </dev/null
}

mkdir -p "$LAB_EVIDENCE_DIR"
printf 'profile\tkind\tsession\toutcome\texit code\ttool results\tdetail\n' >"$OUT"
for kind in no-tool files bash; do
  for session in $(seq "$SESSIONS"); do
    docker restart -t 0 "$CONTAINER" >/dev/null
    docker exec "$CONTAINER" rm -f "$FILE" /workspace/core   # an abort can leave a core file
    rc=0; log="$(run_session "${SCRIPTS[$kind]}")" || rc=$?
    results="$(grep -c '"type":"tool_result"' <<<"$log" || true)"
    failed="$(grep -c '"is_error":true' <<<"$log" || true)"
    if [[ "$rc" -eq 0 && "$failed" -eq 0 ]] && grep -q '"subtype":"success"' <<<"$log"; then outcome=completed
    elif grep -q 'dumped core\|futex facility' <<<"$log"; then outcome=aborted
    else outcome=failed; fi
    if [[ "$outcome" == completed && "$kind" == bash ]]; then
      detail="$(grep -o 'ran as [0-9]\+' <<<"$log" | head -n 1)"
    else
      detail="$(grep -v '^{' <<<"$log" | head -n 1 || true)"
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$PROFILE" "$kind" "$session" "$outcome" "$rc" "$results" "$detail" >>"$OUT"
  done
  info "[$PROFILE] $kind: $(awk -F'\t' -v k="$kind" '$2 == k { n[$4]++ } END { for (o in n) printf "%s %d  ", o, n[o] }' "$OUT")(of $SESSIONS)"
done
docker exec "$CONTAINER" rm -f "$FILE" /workspace/core
ok "Sessions listed in $OUT"
