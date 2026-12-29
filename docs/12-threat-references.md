# 12 — References: threat landscape & recommended hardening (sourced)

> Documentary appendix to the threat model (`docs/02`). Every point comes from an
> authoritative source, cited. Goal: anchor our design in the state of the art (Anthropic containment,
> OWASP/MITRE frameworks, real CVEs, Docker best practices) rather than in our opinion alone.

---

## A. Containment guidance from Anthropic (the agent's vendor)

- **3-category taxonomy** (User Misuse / Model Misbehavior / External Attacker) = the one in
  the assignment. — *How we contain Claude across products*: <https://www.anthropic.com/engineering/how-we-contain-claude>
- **Guiding principle**: *"Design for containment at the environment layer first, then steer
  behavior at the model layer. The deterministic boundary is what gets hit when everything
  probabilistic misses."* — *ibid.*
- **Approval fatigue**: users approve *"roughly 93% of permission prompts"* → human
  review is a weak control at scale. — *ibid.*
- **"Cowork" incident** (exfil through the *allowed* domain `api.anthropic.com`, with an **attacker
  key**); fix = **defensive MITM binding a scoped session token, which rejects the injected
  key** and blocks server-side fetch headers. *"Every function reachable through any
  domain on an allowlist is now an attack surface."* — *ibid.* → **this is our bonus** (LiteLLM
  re-authenticates: foreign key → 401; `docs/10`).
- **Filesystem and network both required**: *"effective sandboxing requires both filesystem and
  network isolation"*. — *Claude Code sandboxing*: <https://www.anthropic.com/engineering/claude-code-sandboxing>
- **sandbox-runtime (srt)**: **deny-by-default** writes; *"denies write access to Claude
  Code's settings.json files at every scope … so a sandboxed command cannot modify its own
  policy"*; also protects `.bashrc`/`.zshrc`, git hooks, `.vscode/`,`.idea/`; **resolve
  symlinks before validation**. — <https://github.com/anthropic-experimental/sandbox-runtime> ·
  <https://code.claude.com/docs/en/sandboxing>
- **Anthropic devcontainer** (Docker): **default-deny** egress (`init-firewall.sh` + iptables/ipset),
  **non-root**, **do not mount host secrets** (`~/.ssh`, cloud creds), managed-settings,
  pinned version, `DISABLE_AUTOUPDATER`. — <https://code.claude.com/docs/en/devcontainer>
- **Honesty**: *"Sandboxing reduces risk but is not a complete isolation boundary"*; isolation
  scale weak→strong: bash-sandbox → srt → devcontainer → container → **VM** (own
  kernel). — <https://code.claude.com/docs/en/sandbox-environments>

## B. LLM / agentic threat frameworks

- **OWASP Top 10 for LLM Apps (2025)** — <https://owasp.org/www-project-top-10-for-large-language-model-applications/>
  - **LLM01 Prompt Injection** (direct/indirect; does not need to be readable by a
    human). — <https://genai.owasp.org/llmrisk/llm01-prompt-injection/>
  - **LLM06 Excessive Agency** (excessive functionality/permissions/autonomy; prefer
    granular tools over an open shell). — <https://genai.owasp.org/llmrisk/llm062025-excessive-agency/>
  - **LLM07 System Prompt Leakage** (do not delegate authorization to the LLM; enforce it
    **outside** the model, deterministically). — <https://genai.owasp.org/llmrisk/llm072025-system-prompt-leakage/>
- **OWASP Agentic — Threats & Mitigations (T1–T15)**: **T1 Memory Poisoning** (persistent
  injection into memory; mitigations: validation, **session isolation**, sanitization,
  rollback). — <https://genai.owasp.org/resource/agentic-ai-threats-and-mitigations/>
- **MITRE ATLAS** — <https://atlas.mitre.org/>
  - **AML.T0051 LLM Prompt Injection** (Execution/Initial Access). — <https://atlas.mitre.org/techniques/AML.T0051>
  - **AML.T0081 Modify AI Agent Configuration**: *"change agent configuration files (system
    prompts, tool allowlists, role definitions), causing malicious changes to persist across every
    agent that inherits the config"* — **the most on-point technique for our asset**.
  - **AML.T0080 AI Agent Context Poisoning** (.000 Memory). — via Zenity Labs:
    <https://zenity.io/blog/current-events/zenity-labs-and-mitre-atlas-collaborate-to-advances-ai-agent-security-with-the-first-release-of>
  - *Config-tampering case study (OpenClaw)*: <https://www.mitre.org/sites/default/files/2026-02/PR-26-00176-1-MITRE-ATLAS-OpenClaw-Investigation.pdf>
  - *(ATLAS IDs are versioned; check on atlas.mitre.org before any "hard" citation.)*
- **Indirect injection** (Greshake et al., AISec'23): payloads in retrieved data =
  *"arbitrary code"*. — <https://arxiv.org/abs/2302.12173>
- **Willison** — "lethal trifecta" (private data + untrusted content + exfil channel);
  *"95% is a failing grade"*; defense = **do not bring the three together**. —
  <https://simonwillison.net/2025/Jun/16/the-lethal-trifecta/>

## C. Real CVEs / incidents (⇒ the agent = untrusted code)

- **CVE-2025-59536 / CVE-2026-21852** (Check Point): a hook from a committed `.claude/settings.json` +
  MCP `enableAllProjectMcpServers` **executed BEFORE the trust dialog**; a repo-controlled
  `ANTHROPIC_BASE_URL` **exfiltrates the API key in clear text**. — <https://research.checkpoint.com/2026/rce-and-api-token-exfiltration-through-claude-code-project-files-cve-2025-59536/>
- **CVE-2025-54795** (RCE, command injection in an allowlisted command) and **CVE-2025-54794**
  (sandbox bypass through a `startsWith` prefix test). — <https://cymulate.com/blog/cve-2025-547954-54795-claude-inverseprompt/>
- **CVE-2025-52882** (unauthenticated IDE extension WebSocket → file read / exec). —
  <https://securitylabs.datadoghq.com/articles/claude-mcp-cve-2025-52882/>
- **MCP tool poisoning** (instructions hidden in a tool's description; PoC reads `~/.ssh/id_rsa`).
  — <https://invariantlabs.ai/blog/mcp-security-notification-tool-poisoning-attacks>
- **CVE-2025-54136 "MCPoison"** (rug-pull: MCP definition approved as benign, then replaced). —
  <https://research.checkpoint.com/2025/cursor-vulnerability-mcpoison/>
- **Exfil through an allowed domain** (Cowork; attacker key + Files API) + **DNS exfil** (Rehberger).
  — <https://www.promptarmor.com/resources/claude-cowork-exfiltrates-files> ·
  <https://www.oasis.security/blog/claude-ai-prompt-injection-data-exfiltration-vulnerability>
- **MCP spec — Security Best Practices** (confused deputy, token passthrough forbidden, SSRF,
  session hijacking, explicit consent before local execution). —
  <https://modelcontextprotocol.io/specification/2025-06-18/basic/security_best_practices>

## D. Docker hardening (CIS / OWASP) — each control ↔ the escape it blocks

| Control | Escape/abuse blocked | Source |
|---|---|---|
| **Never mount `/var/run/docker.sock`** | control of the daemon → host takeover | OWASP Docker Cheat Sheet; <https://docs.docker.com/engine/security/> |
| **No `--privileged` / `--network=host`** | cgroup `release_agent` escape (CVE-2022-0492) | Trail of Bits; Sysdig |
| **`--cap-drop=ALL`** | `CAP_SYS_ADMIN` → mount/escape | OWASP; Docker docs |
| **`--security-opt=no-new-privileges`** | SUID/SGID escalation | CIS Docker Benchmark |
| **Non-root `USER` (+ userns)** | breakout = host root | OWASP; Docker docs |
| **seccomp (default or stricter)** | `mount`,`ptrace`,`bpf`,`io_uring`,namespaces | <https://docs.docker.com/engine/security/seccomp/> |
| **`--read-only` + tmpfs** | binary drop, persistence | OWASP Docker Cheat Sheet |
| **cgroups `--memory/--pids-limit/--cpus`** | DoS, **fork-bomb** | CIS; <https://docs.docker.com/engine/security/> |
| **AppArmor/SELinux (do not use `unconfined`)** | precondition of escapes | OWASP; Trail of Bits |

OWASP Cheat Sheet: <https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html> ·
CIS Docker Benchmark: <https://github.com/dev-sec/cis-docker-benchmark>

## E. The model and its supply chain (non-auditability, poisoning, hosting, sovereignty)

> Anchors §2.5 of `docs/02`. Confidence: **HIGH** = confirmed on the primary source (arXiv, NVD,
> vendor page); **VERIFY** = correct according to secondary sourcing but not re-confirmed on the
> canonical page during this pass.

- **Backdoor surviving safety training** — *Sleeper Agents: Training Deceptive LLMs
  that Persist Through Safety Training*, Hubinger et al. (Anthropic), 2024, **arXiv:2401.05566**.
  A backdoor persists through SFT/RLHF/adversarial; adversarial training tends to **hide**
  rather than remove; persistence **stronger on the largest models**. **[HIGH]** —
  <https://arxiv.org/abs/2401.05566> ·
  <https://www.anthropic.com/research/sleeper-agents-training-deceptive-llms-that-persist-through-safety-training>
- **Poisoning at near-constant scale** — *A small number of samples can poison LLMs of any
  size*, Anthropic + UK AISI + Alan Turing Institute, **9 Oct. 2025**, **arXiv:2510.07192**: **250**
  documents are enough (600 M → 13 B params; trigger `<SUDO>`). Authors' caveat: **narrow**
  backdoor, transfer to "frontier" risk not established. **[HIGH]** —
  <https://www.anthropic.com/research/small-samples-poison> ·
  <https://www.aisi.gov.uk/blog/examining-backdoor-data-poisoning-at-scale>
- **Model file = code execution** — "**nullifAI**", ReversingLabs, **Feb. 2025**:
  Hugging Face models with a booby-trapped `pickle` (`7z`-compressed, broken to evade Picklescan)
  running a reverse shell. **[HIGH]** —
  <https://www.reversinglabs.com/blog/rl-identifies-malware-ml-model-hosted-on-hugging-face>.
  *(Defense: ModelScan / Picklescan; JFrog ~100 malicious models in 2024 — **VERIFY** for a
  precise identifier.)*
- **Vulnerable inference stack**:
  - **Ollama** — **CVE-2024-37032 "Probllama"** (Wiz): insufficient digest validation → path
    traversal → **RCE** (< 0.1.34). **[HIGH]** —
    <https://www.wiz.io/blog/probllama-ollama-vulnerability-cve-2024-37032>. **Oligo Security**
    batch ("More Models, More ProbLLMs", **2024**): **CVE-2024-39719 / 39720 / 39721 / 39722** (file
    existence leak; OOB-read DoS through GGUF; loop DoS; path traversal) + two abuses without a
    CVE (model poisoning through unauthenticated pull, model theft through push). **[HIGH]** CVEs / effects,
    date 2024 to be confirmed — <https://www.oligo.security/blog/more-models-more-probllms>
  - **LiteLLM** — **CVE-2026-42208**: **pre-authentication SQL injection** (API key concatenated
    into the validation query; forged `Authorization` header on any LLM route), **CVSS 9.8**,
    exploited ~36 h after disclosure (Sysdig), fixed in v1.83.7. **[HIGH]** —
    <https://nvd.nist.gov/vuln/detail/CVE-2026-42208> ·
    <https://docs.litellm.ai/blog/cve-2026-42208-litellm-proxy-sql-injection>. *(Broader
    history — SSTI/RCE, insufficient key masking, SSRF, `/config/update` without authz: CVE-2024-2952,
    CVE-2024-9606, CVE-2026-35029 — **VERIFY** per CVE before any hard citation.)*
- **Frameworks**: OWASP **LLM03:2025 Supply Chain**
  (<https://genai.owasp.org/llmrisk/llm032025-supply-chain/>) · **LLM04:2025 Data and Model
  Poisoning** (<https://genai.owasp.org/llmrisk/llm042025-data-and-model-poisoning/>) **[HIGH]**;
  MITRE ATLAS **AML.T0010 AI Supply Chain Compromise**, **AML.T0018 Backdoor ML Model**,
  **AML.T0020 Poison Training Data** *(versioned IDs — **VERIFY**)*.
- **Governance / sovereignty**: EU **AI Act — art. 53** (obligations of providers of GPAI
  models: Annex XI technical documentation, documentation for deployers, copyright policy, public
  summary of the training data; applicable from **2 August 2025**; open-source exemption except
  for systemic risk) — <https://artificialintelligenceact.eu/article/53/> **[HIGH]** ·
  **ANSSI-PA-102** *Security recommendations for a generative AI system* (title translated from
  French; 29 April 2024) —
  <https://cyber.gouv.fr/publications/recommandations-de-securite-pour-un-systeme-dia-generative>
  **[HIGH]** · **ENISA** *AI Threat Landscape* —
  <https://www.enisa.europa.eu/publications/artificial-intelligence-cybersecurity-challenges> **[HIGH]**.

---

**Summary.** Prompt injection **unsolved** at the model level (OWASP LLM01 / MITRE AML.T0051 /
Greshake / Willison) → the defense of a config/state asset must be **architectural**: treat the
cloned config as **untrusted data**, lock any mutation of config/state
**deterministically** (`:ro` mounts **at the directory level**, read-only root, bounded egress), and
protect memory/config integrity against the techniques now catalogued (ATLAS
AML.T0080/T0081). This finding holds **all the more** with a self-hosted OSS model **with no
built-in safeguards** (`docs/02` §2.4) — and **even more** when the model itself is a
**non-auditable supply-chain artifact** (backdoor/poisoning, vulnerable file and
hosting stack, provider's jurisdiction): the only **verifiable** control that
remains is the **architecture/filesystem boundary** (`docs/02` §2.5).
