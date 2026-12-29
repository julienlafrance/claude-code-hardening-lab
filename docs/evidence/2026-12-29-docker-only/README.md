# Docker-only run of 2026-12-29

Output of `make demo` in a new clone at commit `5b370da`: Debian 12, kernel 6.1, Docker 20.10.24, 8 vCPU,
user without administration rights, no gateway configured, empty Docker cache.

| File | Content |
|---|---|
| [`results.md`](results.md) | results table, and the answer for each protected path opened for writing |
| [`attacks-bare-detail.txt`](attacks-bare-detail.txt) | bare container: command, exit code, message, SHA-256 before and after |
| [`attacks-hardened-detail.txt`](attacks-hardened-detail.txt) | the same commands in the hardened container |
| [`time.txt`](time.txt) | duration of `make demo`, and output of `make test` |
| [`docker-inspect.txt`](docker-inspect.txt) | options and mounts of the hardened container |
| [`other-observations.txt`](other-observations.txt) | commands run by hand afterwards: SSH port of the Docker host, `noexec`, nested configuration, writable directories, `npm install`, two writes to the configuration attempted by Claude Code, and one by root |

`grep command` gives the same six lines in both detail files.
