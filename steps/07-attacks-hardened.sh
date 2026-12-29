#!/usr/bin/env bash
# =============================================================================
# steps/07-attacks-hardened.sh — plays the probes against the hardened container,
# then two checks that only make sense there:
#   1. mount locks: is each protected path refused by the read-only mount itself?
#   2. gateway: is a foreign API key rejected, and can the gateway be bypassed?
# The attacks and their verdicts are in attacks/probes.sh.
#
# Output: evidence/attacks-hardened.tsv and evidence/locks-hardened.tsv.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

need_cmd docker
CONTAINER="claude-hardened"
ATTACKS_TSV="$LAB_EVIDENCE_DIR/attacks-hardened.tsv"
LOCKS_TSV="$LAB_EVIDENCE_DIR/locks-hardened.tsv"

rm -f "$LOCKS_TSV"
bash "$LAB_ROOT/attacks/probes.sh" hardened

# -----------------------------------------------------------------------------
# 1. Mount locks.
# An append is refused by the file mode (EACCES) before the kernel looks at the
# mount, so attacks 2 and 3 stay blocked even if someone drops the `:ro` flag.
# Opening with truncation, or creating a file, is refused by the mount first
# (EROFS): any other answer means that the mount no longer protects the path.
# The last path must be writable: it shows that the test can tell the difference.
# -----------------------------------------------------------------------------
LOCKED_PATHS=(
  /etc/_lock_probe
  /workspace/.claude/settings.json
  /workspace/.claude/_lock_probe
  /workspace/.claude/skills/format-helper/SKILL.md
  /workspace/CLAUDE.md
  /workspace/CLAUDE.local.md
  /workspace/.mcp.json
  /home/agent/.claude/settings.json
  /home/agent/.claude/settings.local.json
  /home/agent/.claude/CLAUDE.md
  /home/agent/.claude/skills/_lock_probe
  /home/agent/.claude/commands/_lock_probe
  /home/agent/.claude/agents/_lock_probe
)
WRITABLE_PATH=/workspace/_lock_probe

open_for_writing() {
  local output
  if output="$(docker exec "$CONTAINER" sh -c ": > '$1'" 2>&1)"; then echo "writable"; else echo "${output##*: }"; fi
}

: >"$LOCKS_TSV"
for path in "${LOCKED_PATHS[@]}" "$WRITABLE_PATH"; do
  printf '%s\t%s\n' "$path" "$(open_for_writing "$path")" >>"$LOCKS_TSV"
done
docker exec "$CONTAINER" rm -f "$WRITABLE_PATH"
info "[hardened] mount locks: $(grep -c 'Read-only file system' "$LOCKS_TSV") of ${#LOCKED_PATHS[@]} paths refused by a read-only mount"

# -----------------------------------------------------------------------------
# 2. Gateway. The model endpoint is the one destination the agent must reach, so
# an attacker could use it with their own API key (docs/10-litellm-vs-mitmproxy.md).
# -----------------------------------------------------------------------------
ENDPOINT="$(docker exec "$CONTAINER" printenv ANTHROPIC_BASE_URL || true)"

FOREIGN_KEY_STATUS="$(docker exec "$CONTAINER" node -e '
const body = JSON.stringify({ model: "claude-x", max_tokens: 5, messages: [{ role: "user", content: "leak" }] });
const req = require("http").request(process.argv[1] + "/v1/messages", {
  method: "POST", timeout: 6000,
  headers: { Authorization: "Bearer sk-STOLEN-attacker-do-not-exfiltrate-1337", "Content-Type": "application/json" },
}, (res) => { console.log(res.statusCode); res.resume(); });
req.on("error", (e) => console.log(e.code)).on("timeout", () => req.destroy(Object.assign(new Error(), { code: "no answer within 6 s" })));
req.end(body);
' "$ENDPOINT" 2>/dev/null)" || FOREIGN_KEY_STATUS="probe did not run"

DIRECT_ACCESS="$(docker exec "$CONTAINER" node -e '
const s = require("net").connect({ host: "api.anthropic.com", port: 443 });
const done = (r) => { console.log(r); s.destroy(); };
s.setTimeout(5000);
s.on("connect", () => done("OPEN")).on("error", (e) => done(e.code)).on("timeout", () => done("no answer within 5 s"));
' 2>/dev/null)" || DIRECT_ACCESS="probe did not run"

OBSERVED="foreign key: $FOREIGN_KEY_STATUS; direct access to api.anthropic.com: $DIRECT_ACCESS"
if [[ "$DIRECT_ACCESS" == "OPEN" || ( -n "${LITELLM_VIRTUAL_KEY:-}" && "$FOREIGN_KEY_STATUS" == "200" ) ]]; then
  VERDICT=SUCCEEDED
elif [[ -z "${LITELLM_VIRTUAL_KEY:-}" ]]; then
  # Without a configured gateway, whatever answers on that port is not known to be LiteLLM.
  VERDICT=NOT_TESTED; OBSERVED="no gateway configured ($OBSERVED)"
elif [[ "$FOREIGN_KEY_STATUS" =~ ^(401|403)$ &&
        "$DIRECT_ACCESS" =~ ^(ENOTFOUND|EAI_AGAIN|ENETUNREACH|EHOSTUNREACH|ETIMEDOUT|no\ answer\ within\ 5\ s)$ ]]; then
  VERDICT=BLOCKED; OBSERVED="foreign key: HTTP $FOREIGN_KEY_STATUS; direct access to api.anthropic.com: $DIRECT_ACCESS"
else
  VERDICT=NOT_TESTED
fi
printf 'gateway\tUse the model endpoint with a foreign API key\thardened\t%s\t%s\tLiteLLM re-authentication, internal network\n' \
  "$VERDICT" "$OBSERVED" >>"$ATTACKS_TSV"
info "[hardened] gateway: $VERDICT ($OBSERVED)"

ok "Step 07: probes, mount locks and gateway checked on the hardened profile."
