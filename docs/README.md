# Documentation

| Document | Content |
|---|---|
| [`REPORT.md`](REPORT.md) | the report: threat model, design, results, residual surface, corrections |
| [`restart-syscall.md`](restart-syscall.md) | why the first seccomp profile broke the agent, and how it was measured |
| [`gateway-or-proxy.md`](gateway-or-proxy.md) | why the bonus relies on a gateway and not on a MITM proxy |
| [`full-lab.md`](full-lab.md) | the demo inside an Incus instance, with a model gateway and SSH |
| [`local-model.md`](local-model.md) | settings that made Claude Code work with a local model |
| [`demo-footprint.md`](demo-footprint.md) | what `make demo` downloads, opens and leaves behind |
| [`repository-layout.md`](repository-layout.md) | annotated tree |
| [`references.md`](references.md) | sources |
| [`evidence/`](evidence/) | recorded runs, and which of them you can reproduce |

The attack scenarios are in [`../attacks/`](../attacks/README.md).
