# Why a gateway that re-authenticates, and not a MITM proxy

[Report, section 7](REPORT.md#7-bonus--exfiltration-through-an-allowed-domain) describes the attack: the
agent must be able to reach its model provider, so an attacker can make it send data to that same
domain with *their* API key. A filter on the destination lets it through.

Anthropic's answer to its own incident is a proxy that terminates TLS inside the sandbox VM, reads the
traffic and rejects any key but the session's
([How we contain Claude across products](https://www.anthropic.com/engineering/how-we-contain-claude)).
That proxy is needed when the sandbox can reach a public domain shared by several customers. In this
lab it cannot:

| What the proxy provides | What the lab uses instead | Tested? |
|---|---|---|
| reject a foreign key | the LiteLLM gateway checks the key of each request, and calls the provider with its own | a foreign key in the `Authorization` header gets HTTP 401 (2026-07-05). A foreign key hidden in the request body was not tested |
| reach nothing but the provider | the container has no route to the Internet; the Docker host itself stays reachable | by `make demo`: a public address cannot be reached |
| keep a trace | the gateway logs key, model, volume and status | on 2026-09-23, without raw output: [`evidence/litellm-logging/`](evidence/litellm-logging/) |
| inspect the content | LiteLLM sees the request in clear text and could inspect it | not enabled in the lab |

One thing the lab does not do is hide the gateway key from the agent: a proxy could hold it and give the
agent a session token. The agent could do the same things with either, and the key is scoped and
revocable. It would matter if the container had a route to the Internet, since a stolen key could then
be replayed from elsewhere.
