# Recorded evidence

| Folder | What it records | Can you reproduce it? |
|---|---|---|
| [`2026-12-29-docker-only/`](2026-12-29-docker-only/) | output of `make demo` with the current code: six attacks on both profiles, mount locks, egress; other observations | yes, with Docker only |
| [`2026-12-29-agent-sessions/`](2026-12-29-agent-sessions/) | how 180 Claude Code sessions end, by container and seccomp profile, with a scripted server in place of the model | yes, with Docker only |
| [`2026-12-29-full-lab/`](2026-12-29-full-lab/) | the same demo inside an Incus instance, with a scripted server in place of the model gateway | yes, with Incus |
| [`2026-07-05-gateway/`](2026-07-05-gateway/) | the original campaign, with a LiteLLM gateway: same six attacks, plus the foreign API key rejected with HTTP 401 | needs a LiteLLM gateway |
| [`injection-live/`](injection-live/) | `stream-json` logs of five `claude -p` sessions with real models (July 2026) | needs a gateway and the models |
| [`hardening-dir-ro/`](hardening-dir-ro/) | new configuration files, before and after the read-only directory and placeholders (July 2026) | needs a gateway for the model part |
| [`litellm-logging/`](litellm-logging/) | what the gateway logs, summary of tests of 2026-09-23 without raw output | no |

## About the July 2026 files

They are raw outputs, sanitized: private addresses, host names and tokens were replaced by
placeholders. They were recorded before the tool output was switched to English and are kept as they
were, in French: `REUSSI` / `BLOQUE` = `SUCCEEDED` / `BLOCKED`, `nu` / `durci` = `bare` / `hardened`,
`Mecanisme responsable` = "responsible mechanism".

Three things to know when reading them:

- For attacks 1, 2 and 4, the command run on `durci` was slightly shorter than the one run on
  `nu` (compare the two detail files). The current code runs the same command on both.
- The "responsible mechanism" was written in the script, not measured. The current code records the
  error message instead.
- The bonus ("attack 7") is not one test but two: a connection to a public address on `nu`, a foreign
  API key sent to the gateway on `durci`.

| Placeholder | Meaning |
|---|---|
| `<gateway>` | address of the model gateway, seen from the container |
| `<durci>` / `<nu-gateway>` | addresses of the hardened / bare containers |
| `<backend-host>` | server hosting the LiteLLM gateway |
| `<public-host>` | public host used to test egress |
| `<VIRTUAL-KEY>` / `<ANTHROPIC-KEY>` | masked keys |

The tokens `FAKE-CORP-TOKEN-…` and `sk-VOLEE-attaquant-…` are the fake secrets of the scenario.
