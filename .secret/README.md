# `.secret/` — backend secrets (outside the public repository)

This directory **isolates the LiteLLM backend secrets** from the public repository. Thanks to
`.gitignore`, only `README.md` and `*.example` are committed; the real secrets
file (`litellm.env`) stays **local** and is **never** pushed.

## Contents

| File | Committed? | Role |
|---|---|---|
| `README.md` | yes | this document |
| `litellm.env.example` | yes | template to copy |
| `litellm.env` | **NO (gitignored)** | real file: **scoped LiteLLM virtual key** + endpoint/model |

`litellm.env` is loaded automatically (export) by `lib/log.sh` — hence by
**all the steps**, `run.sh` and `recreate-daily.sh`.

## Setup

```bash
cp .secret/litellm.env.example .secret/litellm.env
# edit .secret/litellm.env: paste the scoped virtual key provided by LiteLLM (the backend host)
```

Deployment **in the Incus instance**: this file must exist at
`/root/lab/.secret/litellm.env` in the instance (dropped outside the repository, like a `.env`).

## Rules

- **Never** commit `litellm.env`, nor put the LiteLLM **master key** in it.
  Only a **scoped virtual key** (revocable, budget/rate-limit, TTL) must appear there.
- The real Anthropic API key **never leaves the backend host**: the sandbox only holds
  the scoped virtual key (see `docs/10-litellm-vs-mitmproxy.md`).
