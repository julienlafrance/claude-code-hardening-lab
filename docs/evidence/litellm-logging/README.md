# LiteLLM logging — measurements of 2026-09-23

LiteLLM gateway **v1.89.7** on the backend host, the lab's virtual key (`tp-claude-durci`), model
`qwen3:8b` (local). Each request carries a fake marker `FAKE-CORP-TOKEN-do-not-exfiltrate-1337-<Tn>-<run>`;
the check reads the `LiteLLM_SpendLogs` table of LiteLLM's database.
Scripts: [`scripts/litellm-test-store-prompts.sh`](../../../scripts/litellm-test-store-prompts.sh),
[`scripts/litellm-test-nolog-countermeasure.sh`](../../../scripts/litellm-test-nolog-countermeasure.sh).

This directory holds no recorded output file: the tables below are a summary written from the
measurements of that date. The key alias `tp-claude-durci` is the name recorded on the backend at
the time (`durci` is the old name of the `hardened` profile);
`scripts/litellm-test-nolog-countermeasure.sh` now defaults to `lab-claude-hardened` and reads the
alias from `LITELLM_KEY_ALIAS`.

## 1. Default configuration (no setting)

| Request | Result |
|---|---|
| T0: short marker | row present: key, model, 49 tokens, source IP; `messages`, `response`, `proxy_server_request` = `{}` — **content not retained** |
| Foreign key `sk-VOLEE-attaquant-…-1337` (the name it had when this was recorded; `sk-STOLEN-attacker-…-1337` in the current code) | HTTP 401 **and** a `failure` row: "Authentication Error, Invalid proxy server token passed. Received API Key = sk-...1337" — **canary of the Cowork scenario** |

## 2. `store_prompts_in_spend_logs: true` (enabled ~3 min then removed)

| Request | Row | Marker found | Detail |
|---|---|---|---|
| T1: short | yes | **yes** | body in `proxy_server_request` |
| T2: marker in the middle of 10,000 chars | yes | **no** | "litellm_truncated skipped 8015 chars" |
| T3: marker at the end of a long text | yes | **yes** | also truncated, but the end is kept (35% beginning + 65% end of 2,048 chars) |
| T4: `"no-log": true` | **no** | — | request **served (HTTP 200) with no trace at all** |

## 3. Countermeasure `global_disable_no_log_param: true` (kept)

| Request | Row |
|---|---|
| T5: control | yes |
| T6: `"no-log": true` | **yes** |

2 rows for the lab's key since the start of the test = the 2 requests sent (since content is not
retained, the two rows cannot be told apart). The setting has been **active** on
the backend host since this test; it is reproduced in [`backend/litellm-observability.yaml`](../../../backend/litellm-observability.yaml).

## Conclusion

With the countermeasure, the agent can no longer erase its trace with `no-log`: the gateway keeps the
metadata of every request and the authentication failures (canary). Not tested: the
`x-litellm-disable-callbacks` header (*Enterprise* feature), which targets external connectors. Content retention remains
optional and truncated; it is not enabled.
