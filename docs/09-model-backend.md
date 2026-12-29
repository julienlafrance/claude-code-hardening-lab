# 09 — External model backend (APPENDIX)

> **Appendix.** The hardened agent never talks directly to a model provider. Its LLM backend
> is a trusted **external** service — **LiteLLM** on the backend host
> (`backend-host:3101`) — which routes either to **Ollama** (local models) or to the **Anthropic
> API** with its own key (see report §2.3). This appendix describes that server as a **trust
> boundary OUT of the hardening scope**, gives the `docker compose` stack of the backend host (all
> secrets as `${VARS}`), and spells out the key sentence of the lab.

---

## 9.1 Key sentence

> **The agent is hardened; the model comes from a trusted external service** => the **API secret
> is outside the sandbox** and the sandbox has **no direct egress to a third party**. The hardening
> (`:ro` / `cap-drop` / `seccomp` / egress) is **INDEPENDENT of the engine**: the model can be
> changed without touching a single lock of ring 2.

In practice: every Claude Code prompt goes to LiteLLM on the backend host, which serves it
according to the requested model:

- **internal route** — `qwen3:8b` through Ollama (local GPU): no data leaves the perimeter;
- **external route** — `claude-sonnet-5` through the Anthropic API, with **LiteLLM's** API key
  (environment variable on the backend host side): the prompt goes to Anthropic, but no
  Anthropic key is in the sandbox.

---

## 9.2 Trust boundary (the backend host is OUT of scope)

```
[ HARDENED SANDBOX — ring 2 ]                      [ EXTERNAL MODEL SERVER — backend host ]
  claude-hardened (Claude Code)                      backend-host:3101
    ANTHROPIC_BASE_URL = http://172.31.7.1:3101       LiteLLM (Anthropic/OpenAI-compatible gateway)
    ANTHROPIC_AUTH_TOKEN = <scoped LiteLLM key>          |
    ANTHROPIC_API_KEY = (empty)                          +-- route --> Ollama (RTX 3080 Ti): qwen3:8b
        |                                                +-- route --> Anthropic API: claude-sonnet-5
        |  SINGLE egress: gateway 172.31.7.1:3101        |             (LiteLLM's API key, not the agent's)
        v  (lab_internal --internal, Incus device)        +-- litellm-db (PostgreSQL): keys/usage/audit
   =============== TRUST BOUNDARY ================       +-- open-webui (human console)
   (everything on the left is HARDENED and GRADED;        (assumed secured elsewhere,
    the backend host, on the right, is assumed             described at the interface level)
    secured elsewhere)
```

- **On the left (graded)**: the agent and its Docker confinement. This is the **part the lab is
  about**.
- **On the right (out of scope)**: the backend host. We do **not** harden the backend host in
  this lab; we **assume it is secured elsewhere** and describe it only at the **interface**
  level: an address (`backend-host:3101`), a protocol (Anthropic-compatible), an auth (scoped
  LiteLLM key).

### Why this boundary improves the posture

| Criterion | Before (Anthropic / OAuth) | After (external LiteLLM) |
|---|---|---|
| Secret in the sandbox | `sk-ant-...` key / Anthropic OAuth token | **scoped LiteLLM key** only (`ANTHROPIC_API_KEY` empty) |
| Legitimate egress | `api.anthropic.com` (Internet) | **a single** local endpoint: `backend-host` |
| Data (prompts) | go to a third party | stay on the backend host/Ollama (internal route); go to Anthropic through LiteLLM (external route) |
| Revocation / limits / audit | on the Anthropic account side | on the LiteLLM side (revocable scoped key, budget, rate-limit, logs) |

---

## 9.3 Interface seen by the agent (contract)

All the agent knows of the backend host is these variables (injected at runtime from `.env`,
gitignored):

| Variable | Value | Meaning |
|---|---|---|
| `ANTHROPIC_BASE_URL` | `${LITELLM_ENDPOINT}` (hardened default: `http://172.31.7.1:3101`) | where to send requests |
| `ANTHROPIC_AUTH_TOKEN` | `${LITELLM_VIRTUAL_KEY}` | **scoped LiteLLM key** (never the master key) |
| `ANTHROPIC_API_KEY` | *(empty)* | **must stay empty**: otherwise it takes precedence over `AUTH_TOKEN` |
| `ANTHROPIC_MODEL` | `qwen3:8b` (default) or `claude-sonnet-5` | main model |
| `ANTHROPIC_SMALL_FAST_MODEL` | same | auxiliary fast model |

> The dependency on an Anthropic key or on `CLAUDE_CODE_OAUTH_TOKEN` as main auth is
> **removed**. The only credential present in the sandbox is the **scoped LiteLLM** key,
> revocable on the backend host side (see report, §2.3 and §7.2).

---

## 9.4 Stack of the backend host (`docker compose`, secrets as `${VARS}`)

> Given **for documentation purposes**: this stack runs on the backend host (out of the lab's
> scope). **All** secrets are referenced through environment variables; **no** value in clear
> text.

```yaml
# backend-host — model-serving stack (OUT of the lab's hardening scope).
# No secret value in clear text: everything comes from the environment / a gitignored .env.
services:

  litellm:
    image: ghcr.io/berriai/litellm:v1.89.7
    container_name: litellm
    restart: unless-stopped
    ports:
      - "3101:4000"                       # Anthropic/OpenAI-compatible endpoint (backend-host:3101)
    environment:
      LITELLM_MASTER_KEY: ${LITELLM_MASTER_KEY}     # master key (issues the scoped keys) — NEVER in the sandbox
      ANTHROPIC_API_KEY: ${ANTHROPIC_API_KEY}       # external route claude-sonnet-5 — stays on the backend host
      LITELLM_SALT_KEY: ${LITELLM_SALT_KEY}         # encryption of the stored keys
      DATABASE_URL: ${LITELLM_DATABASE_URL}         # postgres://...:${POSTGRES_PASSWORD}@litellm-db:5432/litellm
    depends_on:
      - litellm-db
      - ollama
    # litellm_config.yaml (excerpt):
    #   - model_name: qwen3:8b         -> ollama_chat/qwen3:8b (num_ctx 32768, think: false)
    #   - model_name: claude-sonnet-5  -> anthropic/claude-sonnet-5 (api_key: os.environ/ANTHROPIC_API_KEY)
    #   (+ other Ollama models, outside the lab)

  litellm-db:
    image: postgres:16-alpine
    container_name: litellm-db
    restart: unless-stopped
    environment:
      POSTGRES_DB: ${POSTGRES_DB}
      POSTGRES_USER: ${POSTGRES_USER}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}       # secret -> variable, never in clear text
    volumes:
      - litellm-db-data:/var/lib/postgresql/data

  ollama:
    image: ollama/ollama:latest
    container_name: ollama
    restart: unless-stopped
    deploy:                                         # RTX 3080 Ti (local models)
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: all
              capabilities: [gpu]
    volumes:
      - ollama-models:/root/.ollama                 # local models (including qwen3:8b)

  open-webui:
    image: ghcr.io/open-webui/open-webui:latest
    container_name: open-webui
    restart: unless-stopped
    ports:
      - "3000:8080"                                 # human console (backend host admin, outside the agent)
    environment:
      WEBUI_SECRET_KEY: ${WEBUI_SECRET_KEY}         # secret -> variable
      OPENAI_API_BASE_URL: ${LITELLM_ENDPOINT}      # talks to LiteLLM
      OPENAI_API_KEY: ${OPENWEBUI_LITELLM_KEY}      # scoped key dedicated to open-webui
    depends_on:
      - litellm

volumes:
  litellm-db-data:
  ollama-models:
```

| Service | Image / version | Role |
|---|---|---|
| `litellm` | `ghcr.io/berriai/litellm:v1.89.7` | Anthropic-compatible proxy; issues the scoped keys; logs usage (audit) |
| `litellm-db` | `postgres:16-alpine` | persists LiteLLM's virtual keys, budgets, usage/audit |
| `ollama` | `ollama/ollama` (RTX 3080 Ti GPU) | serves the **local** models (including `qwen3:8b`, selected for the lab) |
| `open-webui` | `ghcr.io/open-webui/open-webui` | human administration console (outside the agent's path) |

> **`v1.89.7`** = authoritative version of LiteLLM on the backend host (upgraded from `v1.89.4` on
> 2026-09-23: `v1.89.4` is vulnerable to **CVE-2026-84377**, an authenticated SSRF that allows
> exfiltrating the model provider's key through routing parameters in the request body —
> exactly the risk of a virtual key held by the sandbox). The secrets (`LITELLM_MASTER_KEY`,
> `POSTGRES_PASSWORD`, `WEBUI_SECRET_KEY`, etc.) remain **variables**: they live in a
> gitignored `.env` on the backend host side, **never** in the lab repository or in the sandbox.
> The sandbox receives **only** the **scoped** key `LITELLM_VIRTUAL_KEY`.

---

## 9.5 In one sentence (for the report)

> The agent's engine is **moved out** to a trusted external service (LiteLLM on the backend host,
> towards Ollama or the Anthropic API): **no Anthropic key in the sandbox**, **a single allowed
> egress** (the LiteLLM gateway). The Docker hardening remains **strictly
> unchanged** — it is independent of the model engine.
