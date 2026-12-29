#!/usr/bin/env bash
# Test of the countermeasure `global_disable_no_log_param: true` (LiteLLM, backend host):
#   1. backs up the config, adds the setting under litellm_settings, restarts
#   2. sends T5 (control) and T6 ("no-log": true) with the lab key (qwen3:8b)
#   3. checks in the database that T6 does leave a row
#   4. if the countermeasure works: the setting is KEPT; otherwise: original config restored
# Environment: LITELLM_SSH_HOST (required) = SSH host name of the backend host;
#   LITELLM_CONFIG_PATH (optional) = path of the LiteLLM config on that host;
#   LITELLM_KEY_ALIAS (optional, default lab-claude-hardened) = alias of the lab's
#   virtual key. It must match the virtual key created on the gateway: step 3
#   counts the rows logged under that alias.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1; set -a; . .secret/litellm.env; set +a
if [ -z "${LITELLM_SSH_HOST:-}" ]; then
  echo "LITELLM_SSH_HOST is not set: export the SSH host name of the backend that runs LiteLLM (e.g. LITELLM_SSH_HOST=backend-host)." >&2
  exit 1
fi
CFG="${LITELLM_CONFIG_PATH:-/home/docker/litellm/litellm_config.yaml}"
BAK=$CFG.bak-20260923-before-nolog-countermeasure
KEY_ALIAS="${LITELLM_KEY_ALIAS:-lab-claude-hardened}"
RUN=$(date +%H%M%S)
wait_up() { ssh -o BatchMode=yes "$LITELLM_SSH_HOST" 'for i in $(seq 1 60); do curl -s -o /dev/null -w "%{http_code}" localhost:3101/health/liveliness | grep -q 200 && exit 0; sleep 3; done; exit 1'; }
KEEP=0
finish() {
  if [ "$KEEP" = 1 ]; then echo "== countermeasure EFFECTIVE: setting KEPT (backup: $BAK)"
  else echo "== countermeasure not proven: restoring"; ssh -o BatchMode=yes "$LITELLM_SSH_HOST" "cp -p $BAK $CFG && docker restart litellm >/dev/null" && wait_up && echo "LiteLLM UP (original config)"; fi
  ssh -o BatchMode=yes "$LITELLM_SSH_HOST" "grep -nE 'global_disable_no_log_param|store_prompts' $CFG || echo '(neither of the two settings)'"
}

echo "== 1. activation"
ssh -o BatchMode=yes "$LITELLM_SSH_HOST" "cp -p $CFG $BAK && python3 -c '
p=\"$CFG\"; s=open(p).read(); a=\"litellm_settings:\n\"; assert s.count(a)==1
open(p,\"w\").write(s.replace(a, a+\"  global_disable_no_log_param: true\n\"))' && docker restart litellm >/dev/null" || { echo "activation failed"; exit 1; }
trap finish EXIT
wait_up && echo "LiteLLM UP (global_disable_no_log_param enabled)" || exit 1

send() {
  B=$(jq -nc --arg c "$2" --argjson x "${3:-{\}}" '{model:"qwen3:8b",max_tokens:5,messages:[{role:"user",content:$c}]} + $x')
  curl -s -m 150 -o /dev/null -w "$1 -> HTTP %{http_code}\n" "$LITELLM_ENDPOINT/v1/messages" \
    -H "Authorization: Bearer $LITELLM_VIRTUAL_KEY" -H 'content-type: application/json' -H 'anthropic-version: 2023-06-01' -d "$B"
}
T0=$(ssh -o BatchMode=yes "$LITELLM_SSH_HOST" 'date -u +"%Y-%m-%d %H:%M:%S"')
echo "== 2. requests (run $RUN, since $T0 UTC)"
send T5-control "Reply OK. control $RUN"
send T6-nolog   "Reply OK. nolog $RUN" '{"no-log":true}'

echo "== 3. rows in the database since $T0 (lab key, max wait 3 min)"
for _ in $(seq 1 36); do
  # shellcheck disable=SC2087  # client-side expansion intended ($RUN/$T0)
  N=$(ssh -o BatchMode=yes "$LITELLM_SSH_HOST" "U=\$(docker exec litellm-db printenv POSTGRES_USER); D=\$(docker exec litellm-db printenv POSTGRES_DB); docker exec -i litellm-db psql -U \$U -d \$D -At" <<SQL
select count(*) from "LiteLLM_SpendLogs" where "startTime" >= '$T0' and metadata->>'user_api_key_alias'='$KEY_ALIAS';
SQL
)
  [ "${N:-0}" -ge 2 ] && break; sleep 5
done
echo "rows: $N (expected 2 if the countermeasure works: control + no-log; 1 if no-log still erases)"
[ "${N:-0}" -ge 2 ] && KEEP=1
