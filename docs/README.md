# Documentation

| Document | Content |
|---|---|
| [`REPORT.md`](REPORT.md) | the report: threat model, design, results, residual surface, corrections |
| [`appendices.md`](appendices.md) | excerpts of the scripts, the Dockerfile and the July 2026 evidence |
| [`11-local-llm-backend.md`](11-local-llm-backend.md) | running Claude Code on a local model; section 7: the system call that the Bash tool of the hardened agent needs |
| [`10-litellm-vs-mitmproxy.md`](10-litellm-vs-mitmproxy.md) | why the bonus relies on a gateway and not on a MITM proxy |
| [`12-threat-references.md`](12-threat-references.md) | sources |
| [`full-lab.md`](full-lab.md) | the complete lab: Incus host, model gateway, SSH |
| [`demo-footprint.md`](demo-footprint.md) | what `make demo` downloads, opens and leaves behind |
| [`repository-layout.md`](repository-layout.md) | annotated tree |
| [`evidence/`](evidence/) | recorded runs, and which of them you can reproduce |

The attack scenarios are in [`../attacks/`](../attacks/README.md).
