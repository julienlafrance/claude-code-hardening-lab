# Repository layout

[Back to the README](../README.md)

```
.
├── run.sh, Makefile           entry points; the Makefile only calls run.sh
├── steps/                     the chain, one script per step
│   ├── 00-preflight.sh        05-attacks-bare.sh
│   ├── 01-incus-host.sh       06-run-hardened.sh
│   ├── 02-build.sh            07-attacks-hardened.sh
│   ├── 03-config-perms.sh     08-results-table.sh
│   └── 04-run-bare.sh         09-teardown.sh
├── attacks/
│   ├── probes.sh              the six attacks and the egress test, played on both containers
│   └── 01-*.md ... 06-*.md    the scenario behind each attack; payloads/ holds injection examples
├── tests/agent/               Claude Code sessions against a scripted gateway
├── agent/                     the image of both containers
│   ├── Dockerfile, entrypoint.sh
│   ├── claude-session         forced command of the SSH sessions
│   └── seccomp-claude.json    system call allowlist of the hardened container
├── config/                    source of the agent configuration; the containers mount copies of it
├── workspace/                 toy project mounted read-write on /workspace
├── lib/log.sh                 logging and configuration copies, sourced by the scripts
├── scripts/
│   ├── check-matrix.sh        the check behind make test
│   ├── incus-host.sh, ssh-bridge.sh, recreate-daily.sh, systemd/    full lab only
│   └── litellm-test-*.sh      gateway logging tests, run over SSH on the gateway host
├── backend/                   LiteLLM logging settings
├── docs/                      report, notes, recorded evidence
└── .secret/                   template for the gateway key

Written by a run, ignored by git: evidence/ and .runtime/ (configuration copies).
```
