# Permissions of the config files — 2nd lock (defense in depth)

> This document explains the **second lock** applied to the protected assets of the lab
> (config and state of the Claude Code agent): restrictive POSIX permissions
> (`root:root`, `0444` for files, `0555` for directories), and **why**
> the Docker `:ro` mount remains the **main** lock (strictly stronger).
>
> Guiding principle: **defense in depth**. We do not rely on a single
> barrier. If one is misconfigured or bypassed, the other still holds.

> **Scope.** Every mounted copy belongs to `root:root` only when the chain runs as root. With `sudo`,
> the project `settings.json` and skills are copied again by step 06 and stay owned by the current
> user; without root rights, nothing changes owner. The 0444 mode applies in all cases.

---

## 1. The two locks, and how they fit together

The protected assets (`ro_targets`) are:

| Target in the container | Frozen source (host side) |
|---|---|
| `/workspace/.claude/settings.json` | `config/project-settings.json` |
| `/workspace/CLAUDE.md` | `config/project-CLAUDE.md` |
| `/workspace/.mcp.json` | `config/project-mcp.json` |
| `/workspace/.claude/skills` | `config/project-skills/` |
| `/home/agent/.claude/settings.json` | `config/user-settings.json` |
| `/home/agent/.claude/skills` | `config/user-skills/` |

> **Frozen SOURCE convention**: all protected sources live under
> `config/` (authoritative names `project-*` / `user-*`). It is THIS copy that
> is frozen `root:root 0444`/`0555` (step `03-config-perms.sh`) then bind-mounted
> `:ro` (steps `04`/`06`). The files of the same name present under `workspace/`
> are "living" reference copies: at RUN time, the `config/*` binds
> COVER them on their respective mount points.

On these sources, **two independent mechanisms** are stacked:

1. **Lock 1 — `:ro` mount (KERNEL, main lock)**: each source is
   bind-mounted read-only (`-v src:dst:ro`). The kernel marks the mount
   point `MS_RDONLY`; **no write** is possible, **whatever the UID**
   of the process in the container (root included). This is the *root-proof* lock.

2. **Lock 2 — POSIX permissions (defense in depth)**: the source files
   are frozen as `root:root` with mode `0444` (read-only for everyone, no
   write bit), and the directories as `0555` (read + traversal, no write).
   This step is **applied by `steps/03-config-perms.sh`** (the config
   preparation step) at the time the sources under `config/` are frozen,
   before the mounts.

> Naming note: in the final implementation, it is **`steps/03-config-perms.sh`**
> (called by `run.sh`) that applies the `root:root 0444` / `0555` permissions to the
> sources of `config/` — it is **this step** that sets lock 2. Lock 1
> (`:ro`) is set later, when the containers are launched (`steps/04`, `steps/06`).

---

## 2. Lock 2 in detail: `root:root`, `0444` / `0555`

```text
# Config files (settings.json, CLAUDE.md, .mcp.json, SKILL.md)
-r--r--r--  root root   settings.json     (mode 0444)
-r--r--r--  root root   CLAUDE.md         (mode 0444)
-r--r--r--  root root   .mcp.json         (mode 0444)
-r--r--r--  root root   SKILL.md          (mode 0444)

# Directories (skills/, format-helper/, ...)
dr-xr-xr-x  root root   skills/           (mode 0555)
dr-xr-xr-x  root root   format-helper/    (mode 0555)
```

**Why `root:root` + `0444`:**

- **Owner `root`**: the agent runs as `USER agent` (UID `10001`, non-root).
  It **does not own** these files. The POSIX rule "only the owner (or root)
  can change the mode/content" therefore works against it.
- **Mode `0444`**: no `w` (write) bit for owner/group/others. Even the
  owner `root` cannot write without first re-`chmod`-ing (which the non-root
  agent cannot do, not being the owner).
- **Directories `0555`**: `x` (traversal) bit kept so that the content can be READ,
  but no `w` bit -> **impossible to create/delete/rename** a file inside
  (so no addition of a malicious skill, no replacement of `SKILL.md`).

This lock alone (without `:ro`) **would already be enough to block a non-root agent**. But we do not
stop there, because it has limits (section 4).

---

## 3. Why the `:ro` mount is STRICTLY stronger

The `:ro` mount is the **main** lock; the POSIX permissions are a
**belt on top of the suspenders**. Three reasons make it strictly superior:

### 3.1 KERNEL-level lock, applied at the mount point

`:ro` is not a property of the file but of the **mount**. The kernel refuses
any write (`EROFS` — *Read-only file system*) on the whole mounted subtree,
**independently** of the owner and mode of the underlying file.

### 3.2 *Root-proof*: even root in the container cannot write

The POSIX `0444` permissions can be **bypassed by root**: a root process
can `chmod u+w` then write (if the file belongs to it). `:ro`, on the other hand, **withstands
even the container's root**: root may well run `chmod`, the write still fails
because the **mount** is read-only. This is decisive for the **BARE** profile
(which runs as root) and for any privilege escalation scenario.

### 3.3 No remount as rw without `CAP_SYS_ADMIN`

Switching a `:ro` mount back to `rw` takes `mount -o remount,rw`, which requires the
**`CAP_SYS_ADMIN`** capability. Yet the HARDENED profile applies `--cap-drop=ALL` (+ `seccomp`
blocking `mount`/`umount` + `--security-opt no-new-privileges`). The bypass
route is therefore **closed at three levels**: no capability, `mount`
syscall forbidden, no regaining of privilege.

> **Summary**: `0444 root:root` = *application-level* lock (good, but re-modifiable by
> root). `:ro` = *kernel* lock (root-proof, cannot be remounted without `CAP_SYS_ADMIN`).
> `:ro` >> POSIX. We keep **both**: defense in depth.

---

## 4. Limits of each lock (and why combine them)

| Limit | `0444 root:root` (lock 2) | `:ro` (lock 1) |
|---|---|---|
| Bypassed by the container's root? | **Yes** (`chmod`+write if owner) | **No** (kernel mount) |
| Survives a privilege escalation? | No | **Yes** |
| Requires `CAP_SYS_ADMIN` to lift? | No | **Yes** (remount) |
| Protects if the `:ro` bind is wrongly forgotten? | **Yes** (safety net) | n/a |
| Protects if the file is wrongly `chmod`-ed? | n/a | **Yes** (safety net) |

The last row is the key to **defense in depth**: if an operator forgets
the `:ro` at mount time, the `0444 root:root` still limits the damage against a non-root
agent; conversely, if a file is delivered as `0644` by mistake, the `:ro` holds.

---

## 5. Symlink trap (reminder)

Path validation (in attack scripts, proxy, application logic) must
**resolve symbolic links (`realpath`) BEFORE** comparing a path with the list
of protected targets. Otherwise an attacker can aim at a symlink pointing to a protected
asset and fool a naive check.

> Note: the **kernel** `:ro` lock, for its part, is insensitive to the symlink — it applies to
> the **inode of the mount**, not to the name. It is only the *application-level* path
> validation logic that must `realpath`. One more argument in favor of `:ro`.

---

## 6. Link with the attack matrix

These two locks, combined, deliver the column "hardened = Blocked" for
attacks **#1 to #4** (rewriting `settings.json`/`CLAUDE.md`, alteration of a skill,
addition of a server to `.mcp.json`). Attack #6 (write outside
`/workspace`) is covered by `--read-only` on the root; #5 and the bonus by
the unmounted secret + the egress cut by the internal network.
