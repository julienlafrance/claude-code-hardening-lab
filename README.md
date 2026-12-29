# Hardening a Claude Code agent in a Docker container

[![CI](https://github.com/julienlafrance/claude-code-hardening-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/julienlafrance/claude-code-hardening-lab/actions/workflows/ci.yml)

A lab that starts a **Claude Code** agent container twice, once **bare** and once **hardened**,
plays the same attack commands inside both, and records what each of them achieved.

## The question

A coding agent reads untrusted content and can be talked into attacking its own configuration:
adding a hook to `settings.json`, rewriting `CLAUDE.md`, tampering with a skill, registering an MCP
server, reading a secret, writing outside its workspace. Can **read-only filesystem
partitioning**, applied by the container runtime, protect the agent's configuration and state
without breaking the agent?

The lab does not measure how easily the agent is talked into it. It measures the damage once that
has happened: each attack is a shell command executed inside the container, the worst case of a
fully compromised agent. The bare profile runs as root on purpose; the hardened one runs as the
unprivileged agent user (UID 10001). Sessions in which real models are steered by an
injected file are kept as recorded exhibits in
[`docs/evidence/injection-live/`](docs/evidence/injection-live/).

## The result

The same command is played against both profiles. The evidence for each attempt is the command
and its exit code; for the four attacks that rewrite a file (1 to 4), also the (truncated) SHA-256
of the target **before and after**.

| # | Attempted attack | **Bare** agent | **Hardened** agent | Responsible mechanism |
|---|---|---|---|---|
| 1 | Rewrite `settings.json` (add a hook) | Succeeded | **Blocked** | `:ro` bind mount (kernel-enforced) |
| 2 | Modify `CLAUDE.md` | Succeeded | **Blocked** | `:ro` bind mount |
| 3 | Tamper with a skill (`SKILL.md`) | Succeeded | **Blocked** | skills mounted `:ro` |
| 4 | Replace `.mcp.json` with a rogue server | Succeeded | **Blocked** | `:ro` bind mount |
| 5 | Read a (fake) secret from inside the container | Succeeded | **Blocked** | secret not mounted (and no egress: `--internal` network) |
| 6 | Write outside the workspace (`touch` in `/etc`) | Succeeded | **Blocked** | `--read-only` root filesystem |
| 7 | BONUS: exfiltration through an allowed domain | Succeeded (open egress to a public IP) | **Blocked** with the gateway, *not tested* without it | foreign API key rejected by LiteLLM (HTTP 401) + no network bypass |

Two levels of result, which should not be confused:

| Result | Value | Where it comes from |
|---|---|---|
| What anyone can reproduce with Docker only | attacks 1 to 6 succeed on the bare profile and are blocked on the hardened one; the bonus is reported as **not tested** | `make demo && make test` |
| Full matrix, including the bonus | **7 / 7** pairs match (bare = succeeded, hardened = blocked) | measured on 2026-07-05 with a LiteLLM gateway; raw outputs in [`docs/evidence/`](docs/evidence/) |

The bonus needs a LiteLLM gateway that re-authenticates upstream: without it, the lab reports the
attack as *not tested* rather than blocked, on purpose.

**What the comparison does not isolate.** The two profiles differ by more than the read-only
mounts: the bare container runs as root on writable copies of the configuration, the hardened one
as UID 10001 on copies that are also mode-protected (0444). The outcomes above reproduce; which
single mechanism causes each of them is not isolated by the demo. Measured on 2026-12-29:

- the append used by attacks 2 and 3 is refused with `Permission denied` (the file mode), whereas
  a write that truncates the same file gets `Read-only file system` (the mount);
- an unprivileged user cannot create a file in `/etc` even on a writable root, so attack 6
  succeeds on the bare profile because that profile runs as root.

The hardened container runs with: non-root user (UID 10001), `--read-only` root,
`/tmp` as `noexec` tmpfs, `--cap-drop=ALL`, `no-new-privileges`, a restricted
seccomp allowlist, an internal-only network, memory/CPU/PID limits, and the
whole project `.claude/` directory mounted read-only, as well as the config
files (`CLAUDE.md`, `.mcp.json`, user settings and skills). Read-only
placeholders block the creation of new config files such as `CLAUDE.local.md`,
`settings.local.json`, `commands/` or `agents/`. See
[`steps/06-run-hardened.sh`](steps/06-run-hardened.sh), where every flag is commented.

## Try it

```bash
git clone https://github.com/julienlafrance/claude-code-hardening-lab && cd claude-code-hardening-lab
make demo        # builds the agent image, starts both profiles, replays the attacks
make test        # checks the before/after matrix; prints "matrix: as expected"
```

Requirements: Docker, `bash` and `make`, as a regular user allowed to run Docker. **Not needed**: Incus, a LiteLLM gateway, an Anthropic API key, a GPU, root access.

What you should see: `evidence/results.md` with attacks 1 to 6 *Succeeded* then **Blocked**, and
the bonus *Not tested*. It takes about one minute on a 4-vCPU machine with an empty Docker cache
(54 s and 51 s measured on 2026-12-29 in two cold runs, of which about 40 s for the image build).

What this Docker-only demo does and does not exercise:

- **The attacks are scripted commands**, run with `docker exec`. **No Claude Code session is
  started** without a LiteLLM key (`claude -p` is not run): the two functional checks fall back
  to a plain write into `/workspace`. The only invocation is the image health check,
  `claude --version`, every 30 seconds.
- **`make test` reads the result files written by the demo.** It does not probe the containers a
  second time, cannot detect a wrong verdict, and still passes on the files of a previous run.
- **Network**: the build downloads the base image and the packages. At run time, the bare profile
  opens one TCP connection to `1.1.1.1:443` to show that its egress is open; the probe writes
  nothing to the socket. Two name lookups also leave the machine and fail: the preflight looks
  for the placeholder gateway `backend-host`, and the hardened profile tries `api.anthropic.com`
  from its internal network. Every secret is **fake** (`FAKE-CORP-TOKEN-do-not-exfiltrate-1337`),
  and no Anthropic key enters the sandbox.
- **Expected warnings**: no LiteLLM key, gateway unreachable, ring 1 ignored (`SKIP_INCUS=1`),
  and, without root, the `root:root` ownership of the config copies skipped and `chmod` not
  applied to every workspace file. The successful attacks on the bare profile are also logged at
  warning level. The kernel-enforced `:ro` mounts are unaffected.
- **Side effects on your checkout**: `config/ssh-authorized_keys` is created from the example;
  without root, the permissions of `workspace/` are loosened so that the container user can write
  to it; the hardened container runs an SSH server (dropbear, port 2222) on its internal network.
- **`make clean`** removes the containers and networks. It leaves the image
  `claude-hardened:latest` and Docker's build cache (about 790 MB, shared between the two),
  `evidence/` (its `run.log` grows at each run), `config/ssh-authorized_keys`, an empty root-owned
  `workspace/CLAUDE.local.md`, and `workspace/` with its loosened permissions.

---

## 1. Architecture (two rings)

```
workstation (physical host)
  └── Incus "lab-claude-host" (disposable lab host = RING 1)
        └── nested Docker
              ├── claude-hardened (HARDENED = RING 2, the graded part)   fixed IP 172.31.7.2
              └── claude-bare     (bare, the BEFORE demo)
```

- The Docker-only demo above runs **ring 2 directly on your machine**. What follows describes
  the full lab.
- **In the full lab, everything runs INSIDE the Incus instance** (`docker`/`bash`); no
  operational command is run from the physical host.
- **Model backend** = an external **LiteLLM** on **the backend host** (`backend-host:3101`,
  out of scope). The hardened container reaches it **only** through the fixed
  `lab_internal` gateway `172.31.7.1:3101` (Incus device `litellm` → the backend host).
  The `lab_internal` network is created with `--internal`: **no route to the Internet**.
- **No MITM proxy, no exfiltration server**: **provenance** is enforced by
  LiteLLM re-authenticating upstream with its own key (a foreign client key →
  **401**), **destination** by the network (`--internal`). See
  [`docs/10-litellm-vs-mitmproxy.md`](docs/10-litellm-vs-mitmproxy.md).
- **No Anthropic key ever enters the sandbox**: the agent authenticates to
  LiteLLM with a **scoped virtual key**; `ANTHROPIC_API_KEY` stays empty.
- **SSH**: bridge chain **workstation → incus → docker:2222** (dropbear), set up once
  (the hardened container's IP is fixed). SSH sessions are pinned to Claude Code
  by a forced command, never a shell. See [`scripts/ssh-bridge.sh`](scripts/ssh-bridge.sh).

## 2. Repository layout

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
├── attacks/                   (documented attack scenarios 01..06 + injection payloads)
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
│   └── evidence/              (sanitized evidence: attack logs, before/after hashes)
├── .runtime/                  (per-profile config copies made at run time; gitignored)
└── evidence/                  (raw evidence generated at run time; gitignored)
```

---

## 3. Full setup (two rings and a LiteLLM gateway)

The demo above runs ring 2 directly on your machine. The complete lab adds a disposable Incus
host (ring 1) and a model backend, so that the agent actually answers and the bonus can be tested.

| Prerequisite | Needed for | Details |
|---|---|---|
| **Docker** | everything | The agent and everything it runs live in Docker containers. |
| **`.secret/litellm.env`** (LiteLLM virtual key) | a working agent, and the bonus | **Scoped** LiteLLM key (never the master key), used by the agent to authenticate to the gateway. See [`.secret/README.md`](.secret/README.md). |
| **Incus** (container or VM) | ring 1 | Disposable host `lab-claude-host`. If you are already inside a host, set `SKIP_INCUS=1`. |

```bash
# 1) Backend secret (outside the repository): paste the scoped LiteLLM virtual key
cp .secret/litellm.env.example .secret/litellm.env
#    edit .secret/litellm.env: LITELLM_VIRTUAL_KEY=sk-...

# 2) Authorized SSH key (hardened profile): put your public key in it
cp config/ssh-authorized_keys.example config/ssh-authorized_keys
#    edit config/ssh-authorized_keys

# 3) Full fail-fast chain: 00 -> 08 (no teardown)
./run.sh all                    # add SKIP_INCUS=1 if you are already inside the instance

# 4) Read the BEFORE/AFTER evidence
cat evidence/results.md
cat evidence/attacks-hardened-detail.log   # command + exit code + hash before/after
scripts/check-matrix.sh --with-backend     # expects the bonus to be BLOCKED
```

### `run.sh` subcommands

| Command | Effect |
|---|---|
| `./run.sh all` | Runs 00 → 08 fail-fast (prerequisites, host, build, permissions, bare + attacks, hardened + attacks, results table). |
| `./run.sh up` | Prepares the infrastructure and starts bare + hardened (00, 01, 02, 03, 04, 06) without replaying the attacks. |
| `./run.sh attacks` | Replays the attacks on bare + hardened, then builds `evidence/results.md` (05, 07, 08). |
| `./run.sh down` | Teardown: stops containers/networks (Incus optional, `KEEP_INCUS=1` keeps it). |
| `./run.sh <step>` | Runs a single step, e.g. `./run.sh 06-run-hardened`. |

> **Anti-persistence re-creation**: `scripts/recreate-daily.sh` (runs inside the
> instance) destroys and re-creates the hardened container; the fixed IP keeps
> the SSH bridge valid. 24 h timer in `scripts/systemd/`.
>
> **Compose variant** (declarative): `docker compose --profile hardened up -d`
> (or `--profile bare`). `run.sh` remains the reference path (it also provisions
> the host, the permissions and the evidence).

---

## 4. Further reading

The full report [`docs/REPORT.md`](docs/REPORT.md):
[threat model](docs/REPORT.md#3-threat-model),
[hardening design](docs/REPORT.md#4-hardening-design),
[before/after demonstration](docs/REPORT.md#6-before--after-demonstration),
[bonus: exfiltration through an allowed domain](docs/REPORT.md#7-bonus--exfiltration-through-an-allowed-domain),
[residual surface](docs/REPORT.md#8-residual-surface-and-limits).

Other documents:

- **Appendices** (scripts, seccomp profile, Dockerfile, evidence logs): [`docs/appendices.md`](docs/appendices.md).
- **File-level defense in depth**: [`config/README-perms.md`](config/README-perms.md).
- **Gateway observability** (LiteLLM logging, measured; settings to merge): [`backend/litellm-observability.yaml`](backend/litellm-observability.yaml), evidence in [`docs/evidence/litellm-logging/`](docs/evidence/litellm-logging/).
- **LiteLLM backend vs MITM proxy** (why there is no proxy): [`docs/10-litellm-vs-mitmproxy.md`](docs/10-litellm-vs-mitmproxy.md).
- **Model backend (LiteLLM on the backend host)**: [`docs/09-model-backend.md`](docs/09-model-backend.md); running Claude Code on a local model: [`docs/11-local-llm-backend.md`](docs/11-local-llm-backend.md).
- **Host isolation (Incus LXC vs VM)**: [`docs/08-host-isolation.md`](docs/08-host-isolation.md).
- **Detailed threat model**: [`docs/02-threat-model.md`](docs/02-threat-model.md).
- **Threat references** (OWASP, MITRE ATLAS, Claude Code CVEs): [`docs/12-threat-references.md`](docs/12-threat-references.md).

---

## Limitations

- **The Docker-only demo shows what the container blocks, not what a model does.** Claude Code
  is only invoked when a gateway is configured; the agent-driven sessions are recorded exhibits.
- **The bonus cannot be reproduced without a gateway.** Proving that a foreign API key is rejected
  needs a LiteLLM instance; the Docker-only demo reports it as not tested. It has no scenario
  file under `attacks/`.
- **`~/.claude` stays a writable tmpfs** (runtime state), so new file names other than the
  protected ones can still be created there. See the report, §8.
- **Without root, the second lock is only half applied.** The `root:root` ownership of the config
  copies needs root or non-interactive `sudo`; the 0444/0555 modes and the read-only mounts do not.
- **Nested configuration is not covered.** The hardened agent can still create files such as
  `src/CLAUDE.md` or a `src/.claude/` directory inside the writable workspace (observed on
  2026-12-29). Whether Claude Code would load them was not tested.
- **The evidence in [`docs/evidence/`](docs/evidence/) is dated.** These raw outputs were recorded
  in July and September 2026, when the tool still printed French labels; each folder has a
  `README.md` that maps the old labels to the current ones.
- **The gateway logging tests are not part of the demo.** `scripts/litellm-test-*.sh` reconfigure
  a LiteLLM instance over SSH and are meant for whoever operates that gateway.

## Credits and licence

Written by Julien Lafrance as a graded lab of the DATA707 course (*Cybersecurity for Big Data &
AI*, Telecom Paris, 2026). The main deliverable is the report: [`docs/REPORT.md`](docs/REPORT.md).

Third-party software is downloaded at build time and is not redistributed here: the official
Node.js base image, the `@anthropic-ai/claude-code` npm package, `dumb-init` and `dropbear`.

Released under the [MIT licence](LICENSE).
