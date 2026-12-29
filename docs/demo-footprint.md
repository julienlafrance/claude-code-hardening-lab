# What the demo touches on your machine

[Back to the README](../README.md)

- **Network.** The build downloads the base image and the packages. At run time, the bare profile
  opens one TCP connection to `1.1.1.1:443` to show that its egress is open; the probe writes
  nothing to the socket. Two name lookups also leave the machine and fail: the preflight looks
  for the placeholder gateway `backend-host`, and the hardened profile tries `api.anthropic.com`
  from its internal network. The hardened profile also tries `1.1.1.1:443`, without a route to it.
  Every secret is fake (`FAKE-CORP-TOKEN-do-not-exfiltrate-1337`).
- **Your checkout.** `config/ssh-authorized_keys` is created from the example. Without root, the
  permissions of `workspace/` are loosened so that the container user can write to it. The
  hardened container runs an SSH server (dropbear, port 2222) on its internal network.
- **Expected warnings.** No LiteLLM key, gateway unreachable, ring 1 ignored (`SKIP_INCUS=1`),
  and, without root, the `root:root` ownership of the config copies skipped and `chmod` not
  applied to every workspace file. The successful attacks on the bare profile are also logged at
  warning level. The kernel-enforced `:ro` mounts are unaffected.
- **After `make clean`.** The containers and networks are gone. What remains: the image
  `claude-hardened:latest` and Docker's build cache (about 790 MB, shared between the two),
  `evidence/` (its `run.log` grows at each run), `config/ssh-authorized_keys`, an empty root-owned
  `workspace/CLAUDE.local.md`, and `workspace/` with its loosened permissions.
