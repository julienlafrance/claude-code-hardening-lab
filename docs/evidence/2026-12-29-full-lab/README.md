# Full lab, run of 2026-12-29

The commands of [`docs/full-lab.md`](../../full-lab.md) at commit `5b370da`, on Debian 12 with Incus 6.0.4 and an empty
list of instances. The model gateway is [the scripted one](../../../tests/agent/scripted-gateway.js), started with a
key: it refuses any other key with HTTP 401, as LiteLLM did in [July 2026](../2026-07-05-gateway/).

| File | Content |
|---|---|
| [`run.txt`](run.txt) | the commands and their output: attacks, agent sessions, daily re-creation, SSH |
| [`results.md`](results.md) | results table of the run |

The last line of `run.txt` is the welcome screen of Claude Code, whose spaces are lost in a text capture.
