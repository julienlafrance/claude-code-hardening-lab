# Docker-only run of 2026-12-29

Unedited output of `make demo` in a fresh clone (Debian 12, kernel 6.1, Docker 20.10.24, 8 vCPU, user
without administration rights, no gateway configured), code at commit `5532f6a`.

| File | Content |
|---|---|
| [`results.md`](results.md) | results table, and the answer for each protected path opened for writing |
| [`attacks-bare-detail.txt`](attacks-bare-detail.txt) | bare profile: command, exit code, message, SHA-256 before and after |
| [`attacks-hardened-detail.txt`](attacks-hardened-detail.txt) | the same commands on the hardened profile |

`grep command` gives the same six lines in both detail files. The gateway check answers `ECONNREFUSED`
because nothing listens on that port; it is reported as not tested.
