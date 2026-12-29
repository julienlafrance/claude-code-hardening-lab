# The Bash tool and `restart_syscall`

The first seccomp profile of the lab broke Claude Code, and the first explanation of the failure was
wrong. This page gives the cause, the correction and the measurement.

## Cause and correction

The profile is an allowlist, and `restart_syscall` was not on it. When a signal such as `SIGCHLD` interrupts
a timed `futex` wait, the kernel resumes the wait through that call. It got `EPERM`, glibc printed
`The futex facility returned an unexpected error code`, and the whole `claude` process aborted, not only the
command that it was running.

The call is now allowed. It only resumes a wait that the same thread had already started, and Docker's
default seccomp profile allows it.

## Measurement

[`tests/agent/measure.sh`](../tests/agent/measure.sh) runs Claude Code 2.1.191 against
[a scripted gateway](../tests/agent/scripted-gateway.js) that answers like the Messages API, with no model
behind it. Sessions completed on 2026-12-29:

| Container | No tool | Write, Read, Edit | One use of the Bash tool | All |
|---|---|---|---|---|
| hardened, without `restart_syscall` | 19 of 20 | 18 of 20 | **0 of 20** | 37 of 60 |
| hardened, current profile | 20 of 20 | 20 of 20 | 20 of 20 | 60 of 60 |
| bare | 20 of 20 | 20 of 20 | 20 of 20 | 60 of 60 |

The sessions that did not complete all aborted with the message above. Claude Code starts commands of its own
in every session (hooks, `git`, the MCP server); why that aborted 3 of the 40 sessions without the Bash tool,
and not the others, was not identified. One line per session, and the commands to measure again:
[`evidence/2026-12-29-agent-sessions/`](evidence/2026-12-29-agent-sessions/). One machine: Debian 12,
kernel 6.1, Docker 20.10.24, 8 vCPU.

`make test-agent` runs a shorter version, three sessions of each kind, and fails if one of them does not
complete. The CI runs it.

## What the lab said before

Until December 2026 this documentation said that seccomp blocked `socketpair`, and that losing the shell was
intended. The profile has always allowed `socketpair`, and any process of the container could start a shell.

The sessions recorded in July 2026 do contain a `socketpair` error, `EACCES`, but on the bare container too,
and the profile answers `EPERM`: that failure came from the machine used then. It did not happen again on
2026-12-29, in the same arrangement of Docker inside an Incus container
([run](evidence/2026-12-29-full-lab/)). Its cause was not identified.
