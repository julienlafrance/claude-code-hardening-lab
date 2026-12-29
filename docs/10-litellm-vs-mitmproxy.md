# 10 — LiteLLM (gateway) vs dedicated mitmproxy — design rationale

> Argument section for the report: why, in **this** architecture, the
> dedicated MITM proxy becomes **redundant**, and which layers actually provide the
> four expected defenses — provenance, destination, content, observability.

---

## 1. The case the TLS-terminating mitmproxy is meant to cover

The defensive TLS-terminating MITM (Anthropic's "proxy in the VM") is the
mitigation of **one specific case**: the one where **egress must include a public
multi-tenant domain**. This is the **Claude Cowork** incident described by Anthropic:

> "Claude, following the instructions, read other files in the workspace and
> called Anthropic's Files API using the attacker's key. The egress proxy checked
> the destination, saw `api.anthropic.com`, and let it through."
> — *Anthropic, "How we contain Claude across products"*

Three conditions make the attack possible:

1. `api.anthropic.com` is **directly reachable** from the sandbox;
2. the egress proxy is a **plain destination filter** (it sees the host, not the identity);
3. the request is **relayed as is**, with the **attacker's key** → upload to the attacker's account.

The TLS-terminating MITM fixes (2) and (3): it inspects the decrypted traffic,
validates **provenance** (session token provisioned by the VM) and **rejects
any foreign key**, even towards an allowed destination.

---

## 2. This architecture removes the case at the source

The attack assumes a **public multi-tenant domain that is directly reachable**. Here, however:

- **The only egress destination is an internal gateway** (LiteLLM on the backend host),
  **not** `api.anthropic.com`.
- This gateway **re-authenticates upstream** with its **own** key (the backend host's)
  and **never honors** a key supplied by the client.
- The **network forbids the bypass**: the container is on a Docker
  `--internal` network (no external route); it can reach **only** the gateway
  (fixed network gateway `172.31.7.1:3101`, Incus device to the backend host).

The Cowork vector (attacker key relayed to a public domain) therefore **no longer
exists**: even if a compromised agent slips an Anthropic key into the payload,
LiteLLM **ignores** it and calls the API with the backend host's key; and the agent
**cannot** reach `api.anthropic.com` directly anyway.

---

## 3. Who provides which defense

| Expected defense (role of Anthropic's MITM) | Provided here by |
|---|---|
| **Provenance / identity** — reject a foreign key | **LiteLLM re-auth**: virtual key validated, client key ignored, upstream call with the backend host's key |
| **Destination** — prevent reaching anything else | **Network lock**: Docker `--internal` |
| **Content inspection** — canary, secret in the body | LiteLLM sees the body in clear text; retention / guardrails possible, **not enabled** in the lab |
| **Observability of attempts** — trace the requests | **LiteLLM logs** (metadata: key, model, volume, status; a foreign key shows up as a 401 failure — measured). A client could erase its row with `"no-log": true` (measured), closed by `global_disable_no_log_param` (measured). Limit: direct outbound attempts blocked by `--internal` are not logged |

The **two defenses that matter** — provenance and destination — are therefore already
provided, each by a **dedicated and better-placed** component than the proxy:
provenance where the real credential lives (the gateway), destination where
routing happens (the network).

---

## 4. The only "extra" role of a proxy — and why its gain is NIL here

The only role **not** covered by LiteLLM + network would be the **session-token ↔
virtual-key swap**: keeping the virtual key **outside the sandbox** (the agent would hold
only an opaque token that a proxy would validate and then replace with the real upstream key).
In **this** architecture, that swap brings **nothing** — here is why, point by point.

The swap protects **against one scenario only**: a virtual key that **leaks** from the
sandbox and that a **third party replays** against the gateway. However:

1. **Egress is locked** (`--internal`): the agent has no route to the Internet. Beyond the
   Docker host, whose own services stay reachable, it can only send data to the gateway. Isolating
   the key therefore protects against a leak that has no direct way out.
2. **The session token = exactly the same capability as the key**: the proxy
   substitutes it back upstream, so a compromised agent **does the same thing** with one or
   the other. The swap does **not** reduce what it can *do*, only what an exfiltrated
   string *looks like*.
3. The virtual key is already **scoped and revocable** (models/budget/rate-limit/TTL):
   even a hypothetical leak would have a **bounded and killable** impact.

The swap therefore only has value **without** an egress lock — that is, in the
**Cowork** case (egress to an uncontrolled public multi-tenant domain), precisely the one
that was **removed** here. **Residual gain of the proxy in this architecture: nil.**

---

## 5. Design decision

The **dedicated MITM proxy is redundant** on the two defenses that matter
(identity → LiteLLM; destination → network) and brings **no** residual gain:
its only "extra" role (the key-outside-the-sandbox swap) only protects against a leak
**made impossible by the egress lock** (see §4). We therefore keep:

- **Re-authenticating LiteLLM gateway** — provenance + scope + budget + audit;
- `--internal` **network lock** — destination;
- **LiteLLM logs** — observability (request metadata; content retention and
  guardrails possible, not enabled in the lab).

The TLS-terminating MITM remains **documented** as the mitigation *of the very case that
was removed* (egress to a public multi-tenant domain). Mentioning it
shows that we understood **why** Anthropic deployed it — and **why this
architecture does not need it**.

---

## 6. Direct answer to the assignment's bonus

The assignment asks to "**propose a fix** (content-inspecting proxy,
scoped session token, defensive MITM)". The verb is **propose** — and the
**three** aspects listed are provided **natively by LiteLLM**, a real,
proven component, not a toy proxy:

| Requested aspect | Provided by LiteLLM |
|---|---|
| **Defensive MITM** | Explicit intermediary (gateway) that interposes, **terminates** the connection and **re-authenticates** upstream with the backend host's key (provenance) |
| **Scoped session token** | LiteLLM **virtual keys** *are* scoped tokens: allowed model(s), budget, rate-limit, TTL, revocable |
| **Content-inspecting proxy** | LiteLLM **sees** the body in clear text (it terminates the connection); it can retain it (`store_prompts_in_spend_logs`) and actively inspect it (PII / canary **guardrails**) |

Honesty caveat: in the lab, content inspection **is not enabled**. LiteLLM
logs the **metadata** of requests (key, model, volume, status) but does not retain the
body, and no guardrail is deployed. Measurements of 2026-09-23 (LiteLLM v1.89.7):
`store_prompts_in_spend_logs`, enabled for the duration of a test, does retain the body, but
**truncated to 2,048 characters per string** (35% beginning + 65% end: a marker in the middle
of a 10,000-character text is lost); and a request carrying `"no-log": true` is **served without
leaving any row** in the database — a compromised agent can therefore erase its trace.
Countermeasure **validated and active** on the backend host:
`litellm_settings: global_disable_no_log_param: true` (the `no-log` request then leaves its
row). Settings: [`backend/litellm-observability.yaml`](../backend/litellm-observability.yaml);
evidence: [`evidence/litellm-logging/`](evidence/litellm-logging/). It is an available
capability, not a demonstrated defense — and active blocking on the model channel would be
debatable anyway (blocking a prompt that legitimately contains data is intrusive).
The two other aspects (provenance + scoped token) are native, active and proven (HTTP 401).

**Conclusion:** demonstrating that a re-authenticating gateway covers these three
aspects — **plus** the network lock for the destination — is a **complete**
fix in the sense of the assignment, and more solid than an ad hoc MITM proxy.
