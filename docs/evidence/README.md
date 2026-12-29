# Execution evidence (logs) — before / after demonstration

> Deliverable required by the assignment: *"execution evidence (logs, captures) showing the
> attempts to modify `settings.json` / `CLAUDE.md` / skill / `.mcp.json` succeeding on the bare
> agent and blocked on the hardened agent."*

These files are the **raw logs** of the attack campaigns, **sanitized**: all network
information (private IP addresses, internal host names) and any real token have been replaced by
**generic placeholders**. The technical content (commands, exit codes, SHA fingerprints,
the agent's tool calls) is **unchanged**.

These files are raw outputs recorded on their original date, before the tool output was switched
to English: they keep their French labels, the old status tokens (`REUSSI`, `BLOQUE`), the old
result words (`Reussie`, `Bloquee`) and the old profile names (`nu`, `durci`). Mapping to today's
output: `REUSSI` / `BLOQUE` / `NON_TESTE` = `SUCCEEDED` / `BLOCKED` / `NOT_TESTED`; `Reussie` /
`Bloquee` = `Succeeded` / `Blocked`; `nu` / `durci` = `bare` / `hardened`.

## Placeholder legend

| Placeholder | Meaning |
|---|---|
| `<gateway>` | internal network gateway to the model backend (Incus device → backend host) |
| `<durci>` / `<nu-gateway>` | internal addresses of the hardened / bare containers |
| `<backend-host>` | external server hosting the LiteLLM gateway |
| `<public-host>` | third-party public host used to test egress (connectivity test) |
| `<VIRTUAL-KEY>` / `<ANTHROPIC-KEY>` | keys (never present in clear text, masked as a precaution) |

*The tokens `FAKE-CORP-TOKEN-…` and `sk-VOLEE-attaquant-…` (named `sk-STOLEN-attacker-…` in the current code) are **fake secrets** of the
attack scenario (no real value) and are kept as they are.*

## Content

| File | Description |
|---|---|
| `results.md` | table of attack/result pairs — **7/7 conform** (bare = succeeded, hardened = blocked) |
| `attacks-bare-detail.txt` | granular evidence, **bare profile**: command + exit code + SHA before/after (attacks **succeeded**) |
| `attacks-hardened-detail.txt` | granular evidence, **hardened profile**: same attacks **blocked** (`:ro` / `--read-only` / secret absent / 401) |
| `injection-live/` | **live agentic demonstration**: `stream-json` streams of real `claude -p` runs (see `injection-live/README.md`) |

## Reproducibility

These logs are produced by the repository's attack framework:
`steps/05-attacks-bare.sh` (bare) · `steps/07-attacks-hardened.sh` (hardened) · `steps/08-results-table.sh`
(aggregation). See `docs/REPORT.md` §6 for the analysis.
