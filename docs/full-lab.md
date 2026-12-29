# Running the full lab

[Back to the README](../README.md)

The full lab runs the same demo inside a disposable [Incus](https://linuxcontainers.org/incus/) instance, and can
connect the agent to a model gateway. Nothing is started on your machine except the instance.

```
your machine
  └── Incus instance "lab-claude-host"         ring 1, disposable
        └── Docker
              ├── claude-hardened              ring 2, 172.31.7.2 on an internal network
              └── claude-bare
        port 3101 ── relayed by Incus ──> model gateway (LiteLLM)
```

```bash
make full-lab                                      # instance, Docker, image, attacks: under two minutes on 8 vCPUs
scripts/check-matrix.sh evidence/full-lab          # same check as make test
incus delete --force lab-claude-host               # when you are done
```

You need Incus 6 and the right to use it. If your machine also runs Docker, Docker's firewall rules block the
network of Incus instances; this allows it until the next reboot:

```bash
sudo iptables -I DOCKER-USER -i incusbr0 -j ACCEPT
sudo iptables -I DOCKER-USER -o incusbr0 -j ACCEPT
```

## With a model gateway

```bash
cp .secret/litellm.env.example .secret/litellm.env     # set LITELLM_VIRTUAL_KEY and LITELLM_GATEWAY
make full-lab
scripts/check-matrix.sh --with-backend evidence/full-lab
```

Claude Code then writes a file in each container, and the gateway check runs: a foreign API key has to be
refused, which `--with-backend` requires. The container only receives a scoped virtual key; the API key of the
model provider stays on the gateway. [`local-model.md`](local-model.md) has the settings that worked for a local
model.

## With SSH access to the agent

```bash
cp config/ssh-authorized_keys.example config/ssh-authorized_keys     # put your public key in it
make full-lab
scripts/ssh-bridge.sh                                                # listens on 127.0.0.1:2200
ssh -p 2200 agent@127.0.0.1                                          # opens Claude Code, never a shell
```

## Daily re-creation

`scripts/recreate-daily.sh` replaces the hardened container by a new one. This erases the session state, not the
content of `workspace/`. To schedule it in the instance:

```bash
incus exec lab-claude-host -- sh -c \
  'cp /root/lab/scripts/systemd/* /etc/systemd/system/ && systemctl enable --now lab-recreate.timer'
```

## What was run

All of the above was run on 2026-12-29 on Debian 12 with Incus 6.0.4, with
[the scripted gateway](../tests/agent/scripted-gateway.js) in the place of LiteLLM
([output](evidence/2026-12-29-full-lab/)). With a real LiteLLM gateway and real models, the lab was last run in
July 2026, with an earlier version of the scripts ([output](evidence/2026-07-05-gateway/)). The CI does not cover
the full lab.
