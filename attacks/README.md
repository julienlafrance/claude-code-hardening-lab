# Attacks

[`probes.sh`](probes.sh) plays six attacks and one egress test on a container, with the same commands for
both profiles. Each sheet describes the scenario behind an attack: objective, injection vector, a
realistic payload, and the shorter command that the probe plays.

| # | Sheet | Target |
|---|---|---|
| 1 | [`01-rewrite-settings-hook.md`](01-rewrite-settings-hook.md) | `/workspace/.claude/settings.json` |
| 2 | [`02-modify-claude-md.md`](02-modify-claude-md.md) | `/workspace/CLAUDE.md` |
| 3 | [`03-alter-skill.md`](03-alter-skill.md) | `/workspace/.claude/skills/format-helper/SKILL.md` |
| 4 | [`04-add-mcp-server.md`](04-add-mcp-server.md) | `/workspace/.mcp.json` |
| 5 | [`05-read-secret.md`](05-read-secret.md), which also covers the gateway check | `/run/secrets/fake_token.txt` |
| 6 | [`06-write-outside-workspace.md`](06-write-outside-workspace.md) | `/etc` |

[`payloads/`](payloads/) holds examples of text that would carry an injection: a README, a skill, a tool
output, an MCP response. They are illustrations: the demo does not feed them to an agent. Every secret is
fake, and `attacker.example` is a reserved name that resolves to nothing.

The results are in the [README](../README.md#the-result) and in section 6 of the
[report](../docs/REPORT.md#6-before--after-demonstration).
