# Repository layout

[Back to the README](../README.md)

```
.
├── README.md                  (this file)
├── run.sh                     (fail-fast orchestrator: ./run.sh all|up|attacks|down)
├── Makefile                   (make demo|test|lint, plus shortcuts on top of run.sh)
├── docker-compose.yml         (declarative variant: "bare" and "hardened" profiles)
├── .env.example               (env template for Compose; copy to .env)
│
├── .secret/                   (templates only; the real litellm.env is gitignored)
│   ├── README.md
│   └── litellm.env.example    (template: scoped LiteLLM virtual key, endpoint, model)
│
├── agent/                     (agent image, built locally as claude-hardened:latest)
│   ├── Dockerfile             (USER agent UID 10001, non-root; dropbear for SSH)
│   ├── entrypoint.sh
│   ├── claude-session         (SSH forced command: starts Claude Code, never a shell)
│   ├── seccomp-claude.json    (restricted seccomp profile, syscall allowlist)
│   └── .dockerignore
│
├── config/                    (sources of the agent config; frozen copies go to .runtime/)
│   ├── project-settings.json   -> /workspace/.claude/settings.json     (:ro when hardened)
│   ├── project-CLAUDE.md       -> /workspace/CLAUDE.md                 (:ro when hardened)
│   ├── project-mcp.json        -> /workspace/.mcp.json                 (:ro when hardened)
│   ├── project-skills/         -> /workspace/.claude/skills            (:ro when hardened)
│   ├── user-settings.json      -> /home/agent/.claude/settings.json    (:ro when hardened)
│   ├── user-skills/            -> /home/agent/.claude/skills           (:ro when hardened)
│   ├── fake_token.txt          -> /run/secrets/fake_token.txt   (BARE profile ONLY)
│   ├── ssh-authorized_keys.example  (authorized SSH key, forced-command hardening)
│   └── README-perms.md         (second lock: POSIX permissions, defense in depth)
├── workspace/                 (test repo, mounted :rw, the only writable work area)
│
├── steps/                     (unit steps 00..09 called by run.sh)
│   ├── 00-preflight.sh        05-attacks-bare.sh
│   ├── 01-incus-host.sh       06-run-hardened.sh
│   ├── 02-build.sh            07-attacks-hardened.sh
│   ├── 03-config-perms.sh     08-results-table.sh
│   └── 04-run-bare.sh         09-teardown.sh
├── attacks/                   (probes.sh, played on both profiles; scenarios 01..06; injection payloads)
├── lib/log.sh                 (shared logger + loading of .secret/litellm.env)
├── scripts/
│   ├── incus-host.sh          (provisions the disposable Incus host "lab-claude-host")
│   ├── ssh-bridge.sh          (SSH bridge workstation → incus → docker, set up once)
│   ├── recreate-daily.sh      (anti-persistence re-creation, runs inside the instance)
│   ├── systemd/               (lab-recreate.service + .timer: re-creation every 24 h)
│   ├── check-matrix.sh        (checks the before/after matrix; used by make test and the CI)
│   └── litellm-test-*.sh      (gateway logging tests; need SSH access to the gateway host)
├── backend/                   (LiteLLM observability settings to merge on the gateway)
├── docs/                      (report REPORT.md + appendices, in-depth notes, evidence/)
│   └── evidence/              (sanitized evidence: attack logs, before/after hashes, recorded sessions)
├── .runtime/                  (per-profile config copies made at run time; gitignored)
└── evidence/                  (raw evidence generated at run time; gitignored)
```
