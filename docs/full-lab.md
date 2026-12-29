# Running the full lab

[Back to the README](../README.md)

The complete lab adds the disposable Incus host and a model backend, so that the agent actually
answers and the bonus can be tested.

| Prerequisite | Needed for | Details |
|---|---|---|
| **Docker** | everything | The agent and everything it runs live in Docker containers. |
| **`.secret/litellm.env`** (LiteLLM virtual key) | a working agent, and the bonus | A **scoped** LiteLLM key, never the master key. See [`.secret/README.md`](../.secret/README.md). |
| **Incus** (container or VM) | ring 1 | Disposable host `lab-claude-host`. If you are already inside a host, set `SKIP_INCUS=1`. |

```bash
# 1) Backend secret (outside the repository): paste the scoped LiteLLM virtual key
cp .secret/litellm.env.example .secret/litellm.env
#    edit .secret/litellm.env: LITELLM_VIRTUAL_KEY=sk-...

# 2) Authorized SSH key (hardened profile): put your public key in it
cp config/ssh-authorized_keys.example config/ssh-authorized_keys
#    edit config/ssh-authorized_keys
#    SSH access needs step 06 to run as root: dropbear only accepts a key file owned by UID 10001

# 3) Full fail-fast chain: 00 -> 08 (no teardown)
./run.sh all                    # add SKIP_INCUS=1 if you are already inside the instance

# 4) Read the BEFORE/AFTER evidence
cat evidence/results.md
cat evidence/attacks-hardened-detail.log   # command + exit code + hash before/after
scripts/check-matrix.sh --with-backend     # expects the bonus to be BLOCKED
```

| Command | Effect |
|---|---|
| `./run.sh all` | Runs 00 → 08 fail-fast (prerequisites, host, build, permissions, bare + attacks, hardened + attacks, results table). |
| `./run.sh up` | Prepares the infrastructure and starts bare + hardened (00, 01, 02, 03, 04, 06) without replaying the attacks. |
| `./run.sh attacks` | Replays the attacks on bare + hardened, then builds `evidence/results.md` (05, 07, 08). |
| `./run.sh down` | Teardown: stops containers and networks (`KEEP_INCUS=1` keeps the Incus instance). |
| `./run.sh <step>` | Runs a single step, for example `./run.sh 06-run-hardened`. |

Two extras: `scripts/recreate-daily.sh` destroys and re-creates the hardened container against
persistence (24 h timer in `scripts/systemd/`), and `docker compose --profile hardened up -d` (or
`--profile bare`) is a declarative variant. `run.sh` remains the reference path. The Compose variant
is weaker: it mounts the configuration read-only file by file and does not lock the `.claude/`
directory, so new configuration files can still be dropped there; the demo does not test it.

## How the full lab is wired

- **Ring 2 is what `make demo` runs**, directly on your machine. In the full lab everything runs
  inside the Incus instance, and no operational command is run from the physical host.
- **Model backend**: an external **LiteLLM** gateway (`backend-host:3101`, out of scope). The
  hardened container reaches it only through the fixed `lab_internal` gateway `172.31.7.1:3101`.
  The `lab_internal` network is created with `--internal`: no route to the Internet.
- **No MITM proxy, no exfiltration server.** Provenance is enforced by LiteLLM re-authenticating
  upstream with its own key (a foreign client key gets a 401), destination by the network
  (`--internal`). See [`docs/10-litellm-vs-mitmproxy.md`](10-litellm-vs-mitmproxy.md).
- **No Anthropic key ever enters the sandbox.** The agent authenticates to LiteLLM with a scoped
  virtual key; `ANTHROPIC_API_KEY` stays empty.
- **SSH**: a bridge chain workstation → Incus → `docker:2222` (dropbear), set up once since the
  hardened container's IP is fixed. SSH sessions are pinned to Claude Code by a forced command,
  never a shell. See [`scripts/ssh-bridge.sh`](../scripts/ssh-bridge.sh).
