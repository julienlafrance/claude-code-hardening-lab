# What the LiteLLM gateway logs (summary of 2026-09-23)

Written from tests made that day on the gateway of the author, LiteLLM 1.89.7. **No raw output was kept**, and the
two scripts, tied to that machine, were removed from the repository in December 2026. Each row is one request
sent with the lab's key, followed by a look at the `LiteLLM_SpendLogs` table.

| Gateway setting | Request | What the log held |
|---|---|---|
| default | short message | a row with key, model and token count; no content |
| default | foreign API key | HTTP 401, and a failure row with the truncated key |
| default | `"no-log": true` in the body | the request was served (HTTP 200) and left **no row** |
| `global_disable_no_log_param: true` | `"no-log": true` in the body | a row |
| `store_prompts_in_spend_logs: true` | marker in a short text | content kept, marker found |
| `store_prompts_in_spend_logs: true` | marker in the middle of 10,000 characters | content cut to 2,048 characters, marker lost |
| `store_prompts_in_spend_logs: true` | marker at the end of a long text | content cut, marker found |

So a client could erase its own trace by default. The setting that prevents it goes in the LiteLLM configuration:

```yaml
litellm_settings:
  global_disable_no_log_param: true
```

Other ways for a client to escape the log were not looked for.
