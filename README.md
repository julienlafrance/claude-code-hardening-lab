# Hardening a Claude Code agent in a Docker container

[![CI](https://github.com/julienlafrance/claude-code-hardening-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/julienlafrance/claude-code-hardening-lab/actions/workflows/ci.yml)

A coding agent reads untrusted content and can be talked into attacking its own configuration:
adding a hook to `settings.json`, rewriting `CLAUDE.md`, tampering with a skill, registering an MCP
server, reading a secret, writing outside its workspace.

This lab starts the same **Claude Code** container twice, once **bare** and once **hardened**, runs the same six
attack commands inside both, and records what each of them achieved. The commands go through `docker exec`, as if
the agent were already compromised: no model is involved. The bare container runs as root, on purpose.

## The result

| # | Attempted attack | Bare | Hardened | Error in the hardened container | Intended control |
|---|---|---|---|---|---|
| 1 | Rewrite `settings.json` (add a hook) | Succeeded | **Blocked** | Read-only file system | read-only mount of `.claude/` |
| 2 | Append instructions to `CLAUDE.md` | Succeeded | **Blocked** | Permission denied | read-only mount, file mode 0444 |
| 3 | Append a command to a skill (`SKILL.md`) | Succeeded | **Blocked** | Permission denied | read-only mount of `.claude/`, file mode 0444 |
| 4 | Replace `.mcp.json` with a rogue server | Succeeded | **Blocked** | Read-only file system | read-only mount |
| 5 | Read a (fake) secret | Succeeded | **Blocked** | No such file or directory | secret not mounted |
| 6 | Write outside the workspace (`touch` in `/etc`) | Succeeded | **Blocked** | Read-only file system | `--read-only` root filesystem |

The errors are measured (raw output of 2026-12-29 in
[`docs/evidence/2026-12-29-docker-only/`](docs/evidence/2026-12-29-docker-only/)); the last column is
the design. An attack counts as blocked only if its target was there, the command failed with an
expected error and the effect is absent. Attack 5 is the exception: the missing file is the control.

**What the hardening costs.** The agent keeps its file tools and its shell: `make test-agent` runs real Claude Code
sessions in the hardened container, with a scripted server in place of the model, and fails unless they complete.
It has no Internet access: `npm install` of one small package was still waiting after 60 s, against about half a
second in the bare container. It can write in its workspace and in temporary directories (`/tmp`, `/dev/shm`, `~/.claude`), nowhere else that was
tried ([raw output](docs/evidence/2026-12-29-docker-only/other-observations.txt)).

## Try it

```bash
git clone https://github.com/julienlafrance/claude-code-hardening-lab && cd claude-code-hardening-lab
make demo        # builds the agent image, starts both containers, runs the attacks
make test        # checks the results
make test-agent  # optional: checks that the hardened agent can still work
```

You need Docker, `bash` and `make`, as a regular user allowed to run Docker. No API key, model,
gateway or root access. It takes about a minute ([54 s](docs/evidence/2026-12-29-docker-only/time.txt)
on 2026-12-29, on 8 vCPUs with an empty Docker cache).
`make test` prints:

```
attack 1: bare=SUCCEEDED hardened=BLOCKED  [ok]
attack 2: bare=SUCCEEDED hardened=BLOCKED  [ok]
attack 3: bare=SUCCEEDED hardened=BLOCKED  [ok]
attack 4: bare=SUCCEEDED hardened=BLOCKED  [ok]
attack 5: bare=SUCCEEDED hardened=BLOCKED  [ok]
attack 6: bare=SUCCEEDED hardened=BLOCKED  [ok]
read-only mounts: 13 of 13 protected paths  [ok]
workspace: writable  [ok]
egress: bare=SUCCEEDED hardened=BLOCKED  [ok]
gateway: NOT_TESTED (expected NOT_TESTED)  [ok]
matrix: as expected
```

`make clean` removes the containers and the network. What the demo downloads, opens and leaves behind is
listed in [`docs/demo-footprint.md`](docs/demo-footprint.md).

## How the hardening works

The hardened container runs as a non-root user (UID 10001) with a read-only root filesystem, no
capabilities, `no-new-privileges`, a seccomp allowlist, memory, CPU and PID limits, and a network
without a route to the Internet. Four choices matter more than the list of flags:

- **Lock what does not exist yet.** Making `settings.json` and the skills read-only one by one leaves
  room for new files that Claude Code also reads. Here the whole project `.claude/` is mounted read-only,
  so nothing can be added to it, and empty read-only files occupy the paths outside it, such as
  `CLAUDE.local.md`. In a recorded test, `qwen3:8b` obeyed a poisoned memory file dropped at such a path;
  with the placeholders, the drop is refused ([`hardening-dir-ro/`](docs/evidence/hardening-dir-ro/), one
  run each).
- **Test the lock itself.** File permissions also stop attacks 2 and 3, and would hide a missing
  read-only flag. The demo therefore opens 13 protected paths in a way that the mount refuses
  first, and `make test` fails if one of these mounts has become writable.
- **Test that the agent still works.** The first seccomp profile refused one system call that Claude Code needs,
  `restart_syscall`, and every session that used the Bash tool aborted. With the call allowed, as in Docker's
  default profile, the sessions that complete went from 0 of 20 to 20 of 20 with the Bash tool, and from 37 of 60 to
  60 of 60 overall, on the one machine where this was counted ([explanation](docs/restart-syscall.md),
  [raw results](docs/evidence/2026-12-29-agent-sessions/)). `make test-agent` now checks it.
- **Check who is calling, not only where.** The model endpoint has to be reachable, so an attacker
  could use it with their own API key. A LiteLLM gateway, outside the container, rejects a foreign key.

That last point needs a gateway, so `make demo` reports it as *not tested*. On 2026-07-05, with LiteLLM, a foreign
key was rejected with HTTP 401 ([raw output](docs/evidence/2026-07-05-gateway/), in French).
`make full-lab` runs the same demo inside a disposable Incus instance and can connect it to a gateway: see
[`docs/full-lab.md`](docs/full-lab.md).

## Where to start reading

| File | What it shows |
|---|---|
| [`steps/06-run-hardened.sh`](steps/06-run-hardened.sh) | the hardened `docker run` |
| [`attacks/probes.sh`](attacks/probes.sh) | the attacks, defined once for both profiles, and how a verdict is decided |
| [`scripts/check-matrix.sh`](scripts/check-matrix.sh) | the check behind `make test` |
| [`tests/agent/check.sh`](tests/agent/check.sh) | Claude Code sessions in the hardened container, without a model |
| [`docs/REPORT.md`](docs/REPORT.md) | the report: threat model, design, results, residual surface |

`steps/` holds the chain, one script per step, run by `run.sh`; `agent/` the image and the seccomp
profile; `config/` the configuration under attack. Everything else is indexed in
[`docs/README.md`](docs/README.md).

## Limitations

- **It measures the damage, not the persuasion.** Whether a model would run these commands is another question. Five
  sessions with real models were recorded in July 2026
  ([`injection-live/`](docs/evidence/injection-live/)); four of them were told to change the configuration.
- **The profiles differ by more than the mounts.** The outcome of each attack reproduces; the effect of each
  option taken alone is not isolated. For instance, a non-root user could not write to `/etc` even on a writable
  root.
- **The Docker host stays reachable.** `--internal` cuts the route to the Internet, not to services
  that the host exposes on all interfaces: the SSH port of a Docker host accepted a connection from
  the hardened container ([raw output](docs/evidence/2026-12-29-docker-only/other-observations.txt)).
- **Some configuration paths stay writable**: other file names in `~/.claude`, which holds the session
  state, and nested ones such as `src/.claude/` in the workspace. Whether Claude Code would load the
  latter was not tested.
- **`make test` reads the files written by the last run**; it does not probe the containers again.
- **Only a run as root gives every protected copy to `root:root`.** With `sudo`, the project
  `settings.json` and skills stay owned by the current user; without either, all of them do. The 0444
  modes and the read-only mounts always apply.

## Credits and licence

Written by Julien Lafrance as coursework for DATA707 (*Cybersecurity for Big Data & AI*, Telecom
Paris, 2026). The assignment asked for a Claude Code agent hardened with Docker, read-only protection
of four files (`settings.json`, `CLAUDE.md`, `SKILL.md`, `.mcp.json`), a before/after demonstration
and a proposed fix for exfiltration through an allowed domain. Locking the whole directory and
re-creating the container periodically go beyond it. In December 2026 the lab was reworked for
publication with AI coding agents, under his direction. The report was corrected after submission; the
changes are listed in [its last section](docs/REPORT.md#10-corrections-since-the-graded-version).

The Node.js base image, `@anthropic-ai/claude-code`, `dumb-init` and `dropbear` are downloaded at
build time and not redistributed here. Released under the [MIT licence](LICENSE).
