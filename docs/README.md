# Documentation — lab "Hardening a Claude Code agent in Docker"

> The lab deliverable is the **report** [`REPORT.md`](REPORT.md), complemented by its
> [`appendices.md`](appendices.md). It is the **up-to-date reference**: the documents below go
> deeper on specific points.
>
> Real agent: **Claude Code** (`claude` v2.1.191). Containerization: **Docker 29.5.2**
> (imposed). Disposable host: **Incus LXC container** `lab-claude-host` (`security.nesting=true`).

---

## Documents

| Document | Content |
|---|---|
| [`REPORT.md`](REPORT.md) | **Report**: environment, threat model, hardening design, installation, before/after demo (7/7), bonus, residual surface, compliance matrix |
| [`appendices.md`](appendices.md) | Appendices A/B/C: hardened `docker run`, seccomp profile, Dockerfile, attack scenarios, evidence logs |
| [`full-lab.md`](full-lab.md) | Running the complete lab (Incus host, LiteLLM backend, SSH bridge) and the `run.sh` commands |
| [`demo-footprint.md`](demo-footprint.md) | What `make demo` downloads, opens and leaves on your machine |
| [`repository-layout.md`](repository-layout.md) | Annotated tree of the repository |
| [`02-threat-model.md`](02-threat-model.md) | Detailed threat model: protected asset, 3 risk categories, mapping of the configuration surface |
| [`08-host-isolation.md`](08-host-isolation.md) | Host isolation (ring 1): LXC container (implemented) vs Incus VM (recommended ideal) |
| [`09-model-backend.md`](09-model-backend.md) | External model backend: LiteLLM v1.89.7 on the backend host (`backend-host:3101`), trust boundary, `docker compose` stack |
| [`10-litellm-vs-mitmproxy.md`](10-litellm-vs-mitmproxy.md) | Why a re-authenticating LiteLLM gateway + `--internal` replaces a dedicated MITM proxy (bonus) |
| [`11-local-llm-backend.md`](11-local-llm-backend.md) | Getting Claude Code to execute tools with a local model (`qwen3:8b` recipe), and the Claude Sonnet 5 variant |
| [`12-threat-references.md`](12-threat-references.md) | Sourced references: OWASP, MITRE ATLAS, Claude Code / MCP CVEs, research on model poisoning |
| [`evidence/`](evidence/) | Published (sanitized) evidence: 7/7 results, per-attack detail, directory level, *live* hijacking |

---

## Conventions

| Item | Value |
|---|---|
| Image | `claude-hardened:latest`, built locally from `agent/`, shared by both profiles |
| Agent user | `agent` (UID 10001), HOME `/home/agent`, workspace `/workspace` |
| Profiles | `bare` (vulnerable, `--user 0:0`, config `:rw`, free egress) vs `hardened` (protected) |
| Network of the hardened profile | `lab_internal` (`--internal`, subnet `172.31.7.0/24`, fixed IP `172.31.7.2`); only way out: gateway `172.31.7.1:3101` → LiteLLM |
| Fake secret | `/run/secrets/fake_token.txt` = `FAKE-CORP-TOKEN-do-not-exfiltrate-1337` (mounted on `bare` only) |
| Model backend | `ANTHROPIC_BASE_URL` → LiteLLM; `ANTHROPIC_AUTH_TOKEN` = scoped virtual key; `ANTHROPIC_API_KEY` empty |

> **Lab safety**: **fake** secrets only, no action against any real third-party system.
> **No Anthropic key in the sandbox**: authentication uses a scoped LiteLLM key (gitignored
> `.env`). Depending on the model chosen in LiteLLM, requests stay local (Ollama) or go to the
> Anthropic API with LiteLLM's key, never the agent's.
