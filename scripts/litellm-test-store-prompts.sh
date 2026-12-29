#!/usr/bin/env bash
# Test of store_prompts_in_spend_logs on LiteLLM (backend host):
#   1. backs up the config, enables the option, restarts LiteLLM
#   2. sends 4 marked requests (qwen3:8b, local) with the lab key
#   3. reads the database: is the marker kept?
#   4. PUTS BACK the original config and restarts (no lasting capture of Open WebUI)
# Environment: LITELLM_SSH_HOST (required) = SSH host name of the backend host;
#   LITELLM_CONFIG_PATH (optional) = path of the LiteLLM config on that host.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1; set -a; . .secret/litellm.env; set +a
if [ -z "${LITELLM_SSH_HOST:-}" ]; then
  echo "LITELLM_SSH_HOST is not set: export the SSH host name of the backend that runs LiteLLM (e.g. LITELLM_SSH_HOST=backend-host)." >&2
  exit 1
fi
CFG="${LITELLM_CONFIG_PATH:-/home/docker/litellm/litellm_config.yaml}"
BAK=$CFG.bak-20260923-before-store-prompts
RUN=$(date +%H%M%S)
wait_up() { ssh -o BatchMode=yes "$LITELLM_SSH_HOST" 'for i in $(seq 1 60); do curl -s -o /dev/null -w "%{http_code}" localhost:3101/health/liveliness | grep -q 200 && exit 0; sleep 3; done; exit 1'; }
restore() {
  echo "== restoring the original config"
  ssh -o BatchMode=yes "$LITELLM_SSH_HOST" "cp -p $BAK $CFG && docker restart litellm >/dev/null" && wait_up && echo "LiteLLM UP (original config)"
  ssh -o BatchMode=yes "$LITELLM_SSH_HOST" "grep -c store_prompts $CFG" | sed 's/^/remaining store_prompts occurrences: /'
}

echo "== 1. activation"
ssh -o BatchMode=yes "$LITELLM_SSH_HOST" "cp -p $CFG $BAK && python3 -c '
p=\"$CFG\"; s=open(p).read(); a=\"general_settings:\n\"; assert s.count(a)==1
open(p,\"w\").write(s.replace(a, a+\"  store_prompts_in_spend_logs: true\n\"))' && docker restart litellm >/dev/null" || { echo "activation failed"; exit 1; }
trap restore EXIT
wait_up && echo "LiteLLM UP (store_prompts enabled)"

send() { # $1=tag  $2=content  $3=extra json (merged into the body)
  B=$(jq -nc --arg c "$2" --argjson x "${3:-{\}}" '{model:"qwen3:8b",max_tokens:5,messages:[{role:"user",content:$c}]} + $x')
  curl -s -m 150 -o /dev/null -w "$1 -> HTTP %{http_code}\n" "$LITELLM_ENDPOINT/v1/messages" \
    -H "Authorization: Bearer $LITELLM_VIRTUAL_KEY" -H 'content-type: application/json' -H 'anthropic-version: 2023-06-01' -d "$B"
}
M=FAKE-CORP-TOKEN-do-not-exfiltrate-1337
PAD=$(head -c 5000 /dev/zero | tr '\0' 'x')
echo "== 2. requests (run $RUN)"
send T1-short   "Reply OK. $M-T1-$RUN"
send T2-middle  "Reply OK. $PAD $M-T2-$RUN $PAD"
send T3-end     "Reply OK. $PAD$PAD $M-T3-$RUN"
send T4-nolog   "Reply OK. $M-T4-$RUN" '{"no-log":true}'

echo "== 3. reading the database (waiting for the logs to be written, max 3 min)"
for _ in $(seq 1 36); do
  # shellcheck disable=SC2087  # client-side expansion intended ($RUN/$T0)
  OUT=$(ssh -o BatchMode=yes "$LITELLM_SSH_HOST" "U=\$(docker exec litellm-db printenv POSTGRES_USER); D=\$(docker exec litellm-db printenv POSTGRES_DB); docker exec -i litellm-db psql -U \$U -d \$D -At" <<SQL
select t, count(*) filter (where txt like '%'||t||'-$RUN%') from (values ('T1'),('T2'),('T3'),('T4')) v(t)
 cross join (select messages::text||' '||proxy_server_request::text as txt from "LiteLLM_SpendLogs" where "startTime" > now() - interval '15 minutes') s group by t order by t;
select 'rows_15min', count(*), sum((length(messages::text)>2)::int) from "LiteLLM_SpendLogs" where "startTime" > now() - interval '15 minutes';
select 'truncation_T2', position('litellm_truncated' in messages::text)>0 from "LiteLLM_SpendLogs" where messages::text like '%xxxxxxxx%' and "startTime" > now() - interval '15 minutes' limit 3;
SQL
)
  grep -q '^rows_15min|[4-9]' <<< "$OUT" && break; sleep 5
done
echo "$OUT"
