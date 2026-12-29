# How Claude Code sessions end, 2026-12-29

One line per session: container, kind of session, outcome, exit code, number of tool results, and the first
line that Claude Code printed outside its JSON output, or the user that the Bash command ran as. Debian 12,
kernel 6.1, Docker 20.10.24, 8 vCPU, Claude Code 2.1.191, no model.

| File | Container |
|---|---|
| [`hardened.tsv`](hardened.tsv) | hardened, previous seccomp profile, without `restart_syscall` |
| [`hardened-restart-syscall-allowed.tsv`](hardened-restart-syscall-allowed.tsv) | hardened, `restart_syscall` allowed, as in the current profile |
| [`bare.tsv`](bare.tsv) | bare |

These sessions were run before the change of profile; the first two files were measured with the same image and the
same script. To measure again, two to five minutes per file:

```bash
make demo
tests/agent/measure.sh hardened 20        # writes evidence/agent-sessions-hardened.tsv
tests/agent/measure.sh bare 20

# the same without restart_syscall (overwrites agent-sessions-hardened.tsv)
docker run --rm -i --entrypoint jq claude-hardened:latest \
  '.syscalls[0].names -= ["restart_syscall"]' < agent/seccomp-claude.json > /tmp/refuse-restart.json
SECCOMP_PROFILE=/tmp/refuse-restart.json ./run.sh 06
tests/agent/measure.sh hardened 20
```
