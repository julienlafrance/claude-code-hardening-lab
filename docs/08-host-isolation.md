# 08 — Host isolation (ring 1): LXC container vs VM

> The subject of the assignment is the **Docker** hardening (ring 2). **Ring 1** (the disposable host that
> contains the whole Docker sandbox) is dealt with here: we **implement** an Incus (LXC)
> container and **document** the Incus VM as the ideal target. This chapter justifies that
> choice honestly and states an **explicit recommendation**.

---

## 8.1 Why a ring 1 at all?

Anthropic's principle: "containment at the environment layer first" + **defense in depth**.
Two boundaries are stacked:

- **Ring 1** — disposable Incus host `lab-claude-host`: isolates **the whole lab** (Docker + agent)
  from the student's real machine. Destroyed with one `incus delete --force`: no trace left.
- **Ring 2** — Docker container `claude-hardened` (the **subject of the lab**): applies the
  read-only partitioning + the Docker hardening.

A compromised agent must cross **both** to reach the real host.

---

## 8.2 Implemented: Incus (LXC) container + `security.nesting=true`

```bash
incus launch images:debian/12 lab-claude-host -c security.nesting=true
```

| Criterion | LXC container (implemented) |
|---|---|
| Kernel | **SHARED** with the real host (a single kernel) |
| `security.nesting=true` | **Required** to run nested Docker (loosens isolation) |
| Escape surface | Wider: **one kernel flaw = potential escape** to the host |
| Weight / startup | **Light**, near-instant startup |
| Lab iteration | Quick to create/destroy/replay |
| Security | **Less secure** (shared kernel + nesting) |

> **Honest note for the report.** An LXC container shares the host's kernel; enabling
> `security.nesting=true` to allow nested Docker **weakens** isolation. It is therefore
> **less secure** than a VM. This is a deliberate choice: the **subject of the lab** is the
> **Docker** hardening (ring 2), not host isolation. The LXC choice favors the **iteration
> speed** of the lab.

---

## 8.3 Documented ideal: Incus VM (`--vm`, KVM)

```bash
# IDEAL target (not implemented in this lab, recommended in production):
incus launch images:debian/12 lab-claude-host --vm -c security.secureboot=false
```

| Criterion | Incus VM / KVM (ideal) |
|---|---|
| Kernel | **DEDICATED** (guest kernel separate from the host) |
| Escape surface | **Reduced**: the **KVM hypervisor** must be broken, not just the kernel |
| Isolation | True **kernel isolation** |
| Weight / startup | **Heavier** (disk image, full boot) |
| Security | **More secure** — even a Docker container escape does not hand over the real host's kernel |

---

## 8.4 Summary comparison

| Criterion | LXC (implemented) | KVM VM (ideal) |
|---|---|---|
| Kernel | Shared | Dedicated |
| Escape = | **kernel** flaw | **hypervisor** flaw (harder) |
| Weight | Light | Heavy |
| Startup | Instant | Full boot |
| Docker nesting | `security.nesting=true` (loosens) | native, without loosening the host |
| Verdict | **Chosen** (fast lab iteration) | **Recommended in prod** |

---

## 8.5 Explicit recommendation

> **The best option would be an Incus VM (`--vm`, KVM).** For a real deployment of an autonomous
> coding agent, ring 1 should be a **virtual machine** with a **dedicated kernel**: even if
> the attacker escapes the hardened Docker container (ring 2) **and** the host container, they
> still run into the **KVM hypervisor** boundary, far harder to cross than a flaw
> in the shared kernel.
>
> In this lab, we deliberately chose the **LXC container** (lighter, fast iteration)
> because the evaluation is about the **Docker hardening** (ring 2). The trade-off is
> deliberate and documented: **production -> VM; lab -> LXC + nesting.**

---

## 8.6 Safeguards common to both options (reminder of the pitfalls avoided)

Whatever the ring 1 option, ring 2 is **never weakened**:

- never `-v /var/run/docker.sock` in the agent container;
- never `--privileged`, `--network=host`, `seccomp=unconfined`, or broad `--cap-add`;
- `realpath` (symlink resolution) **before** any path validation.

See the report, §4.6 "Pitfalls explicitly avoided" ([`REPORT.md`](REPORT.md)).
