# References

Sources used by the [report](REPORT.md). Every link answered on 2026-12-29; the CVE entries were
checked against the NVD on that day. The quotations of the report were not checked again.

## Containment, by the vendor of the agent

- Anthropic, [How we contain Claude across products](https://www.anthropic.com/engineering/how-we-contain-claude):
  the three risk categories, containment at the environment layer first, the Cowork incident.
- Anthropic, [Claude Code sandboxing](https://www.anthropic.com/engineering/claude-code-sandboxing) and the
  [sandboxing](https://code.claude.com/docs/en/sandboxing),
  [environments](https://code.claude.com/docs/en/sandbox-environments) and
  [devcontainer](https://code.claude.com/docs/en/devcontainer) documentation.
- [sandbox-runtime](https://github.com/anthropic-experimental/sandbox-runtime): denies writes to
  `settings.json` at every scope.

## Threat frameworks

- OWASP Top 10 for LLM applications (2025):
  [LLM01 prompt injection](https://genai.owasp.org/llmrisk/llm01-prompt-injection/),
  [LLM03 supply chain](https://genai.owasp.org/llmrisk/llm032025-supply-chain/),
  [LLM04 data and model poisoning](https://genai.owasp.org/llmrisk/llm042025-data-and-model-poisoning/),
  [LLM06 excessive agency](https://genai.owasp.org/llmrisk/llm062025-excessive-agency/).
- OWASP, [Agentic AI threats and mitigations](https://genai.owasp.org/resource/agentic-ai-threats-and-mitigations/): T1, memory poisoning.
- [MITRE ATLAS](https://atlas.mitre.org/): AML.T0051 prompt injection, AML.T0080 context poisoning,
  AML.T0081 modify AI agent configuration. Identifiers change between versions.
- Greshake et al., [Not what you've signed up for](https://arxiv.org/abs/2302.12173) (2023): indirect prompt injection.
- Willison, [The lethal trifecta](https://simonwillison.net/2025/Jun/16/the-lethal-trifecta/) (2025).

## Incidents and vulnerabilities

- CVE-2025-59536 and CVE-2026-21852: a committed `.claude/settings.json` ran code, or redirected the API, before the trust
  dialog; fixed in Claude Code 1.0.111 and 2.0.65
  ([Check Point](https://research.checkpoint.com/2026/rce-and-api-token-exfiltration-through-claude-code-project-files-cve-2025-59536/)).
- CVE-2025-54794 and CVE-2025-54795: path restriction bypass and command injection in Claude Code, fixed in 0.2.111 and 1.0.20
  ([Cymulate](https://cymulate.com/blog/cve-2025-547954-54795-claude-inverseprompt/)).
- CVE-2025-54136: an approved MCP server definition replaced afterwards, in Cursor
  ([Check Point](https://research.checkpoint.com/2025/cursor-vulnerability-mcpoison/)); MCP tool poisoning
  ([Invariant Labs](https://invariantlabs.ai/blog/mcp-security-notification-tool-poisoning-attacks)).
- Exfiltration through an allowed domain, Claude Cowork
  ([PromptArmor](https://www.promptarmor.com/resources/claude-cowork-exfiltrates-files)).
- CVE-2024-37032, Ollama ([Wiz](https://www.wiz.io/blog/probllama-ollama-vulnerability-cve-2024-37032));
  CVE-2026-42208, LiteLLM ([NVD](https://nvd.nist.gov/vuln/detail/CVE-2026-42208)).

## The model as an untrusted component

- Hubinger et al., [Sleeper Agents](https://arxiv.org/abs/2401.05566) (2024): a backdoor can survive safety training.
- Anthropic, UK AISI, Alan Turing Institute,
  [A small number of samples can poison LLMs of any size](https://www.anthropic.com/research/small-samples-poison) (2025).
- ReversingLabs, [nullifAI](https://www.reversinglabs.com/blog/rl-identifies-malware-ml-model-hosted-on-hugging-face) (2025):
  code execution when a model file is loaded.
- EU [AI Act, article 53](https://artificialintelligenceact.eu/article/53/);
  [ANSSI-PA-102](https://cyber.gouv.fr/publications/recommandations-de-securite-pour-un-systeme-dia-generative).

## Docker

- Docker, [security](https://docs.docker.com/engine/security/) and
  [seccomp](https://docs.docker.com/engine/security/seccomp/) documentation.
- OWASP, [Docker security cheat sheet](https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html).
