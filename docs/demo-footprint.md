# What the demo touches on your machine

[Back to the README](../README.md)

- **Network.** The build downloads the base image and the packages. At run time, the bare profile
  opens one TCP connection to `1.1.1.1:443` to show that its egress is open; the probe writes
  nothing to the socket. The hardened profile tries `1.1.1.1:443` and `api.anthropic.com:443` from
  its internal network, and fails. Every secret is fake (`FAKE-CORP-TOKEN-do-not-exfiltrate-1337`).
- **Your checkout.** Without root, the
  permissions of `workspace/` are loosened so that the container user can write to it. The
  hardened container runs an SSH server (dropbear, port 2222) on its internal network.
- **Expected warnings.** No gateway key; and, without root, the owner of the configuration copies and part
  of the permissions of `workspace/`, which cannot be changed. The read-only mounts are not affected.
- **After `make clean`.** The containers and networks are gone. What remains: the image
  `claude-hardened:latest` and Docker's build cache (570 MB with an empty cache),
  `evidence/` (its `run.log` grows at each run), an empty root-owned
  `workspace/CLAUDE.local.md`, and `workspace/` with its loosened permissions.
