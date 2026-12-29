# =============================================================================
#  Image: claude-hardened:latest
#  "image" group of the lab — Hardening a Claude Code agent in Docker
# -----------------------------------------------------------------------------
#  ROLE
#    This image ships the real "Claude Code" agent (`claude` CLI) along with
#    the minimum set of tools it needs to work (bash, git, jq...).
#
#  ONE IMAGE FOR BOTH PROFILES
#    The SAME image is used for both the "bare" profile (vulnerable) and the
#    "hardened" profile (protected). What differs between the two profiles is NOT
#    the image but the `docker run` options (USER, --read-only, --cap-drop, seccomp,
#    :ro mounts of the config, network, cgroups limits, secret injection).
#    => So we do NOT harden in the Dockerfile what must be demonstrable
#       BEFORE/AFTER: the hardening lives at RUNTIME. See steps/04-run-bare.sh and steps/06-run-hardened.sh.
#
#  CARDINAL SECURITY PRINCIPLE: NO SECRET IN THE IMAGE
#    No key, no token, no credential is copied or generated here.
#    The secrets (fake ones for this lab) are injected at RUN, never baked
#    into an image layer — otherwise they would leak through `docker save`,
#    `docker history`, a registry, etc.
#
#  Build:  docker build -t claude-hardened:latest -f agent/Dockerfile agent/
#  (the build context is the agent/ directory; see .dockerignore)
# =============================================================================

# -----------------------------------------------------------------------------
#  Base: Node.js LTS on Debian "slim".
#  - Claude Code is distributed through npm => Node + npm are required.
#  - We take the official Node image "bookworm-slim" (Debian 12 slim):
#      * Debian 12 = same family as the lab's Incus host (consistency),
#      * "slim" = reduced attack surface (fewer packages installed),
#      * pinned major tag (Node 22 LTS) => reasonable reproducibility.
# -----------------------------------------------------------------------------
FROM node:22-bookworm-slim

# -----------------------------------------------------------------------------
#  Metadata (traceability for the report / the image audit).
# -----------------------------------------------------------------------------
LABEL org.opencontainers.image.title="claude-hardened"
LABEL org.opencontainers.image.description="Containerized Claude Code agent — shared image for the bare/hardened profiles (hardening at runtime)"
LABEL org.opencontainers.image.vendor="Agentic hardening lab"
LABEL lab.role="agent"

# -----------------------------------------------------------------------------
#  Identity arguments of the non-root user.
#  UID/GID 10001 = authoritative values of the lab. A UID >= 10000 avoids any
#  collision with system accounts and makes it explicit that the agent
#  IS NOT root (file-level defense in depth: even a compromised
#  agent does not have root rights on the inode of the mounted files).
# -----------------------------------------------------------------------------
ARG AGENT_USER=agent
ARG AGENT_UID=10001
ARG AGENT_GID=10001
ARG AGENT_HOME=/home/agent

# -----------------------------------------------------------------------------
#  Environment variables useful to Claude Code and at run time.
#  - NODE_ENV=production: disables the dev extras on the npm side.
#  - NPM_CONFIG_UPDATE_NOTIFIER=false / NPM_CONFIG_FUND=false: silences the network
#    noise and the useless logs at startup.
#  - HOME: points to the agent's HOME (ephemeral state written there at runtime).
#  - IS_SANDBOX=1: tells Claude Code that it runs in a container sandbox
#    (already isolated); avoids the warnings/refusals tied to running as root
#    and is consistent with the fact that isolation is provided by Docker.
#  - CLAUDE_CONFIG_DIR: state/config directory of Claude Code (by default
#    ~/.claude). It is set explicitly so that the entrypoint and the :ro
#    mounts target a known, stable path.
# -----------------------------------------------------------------------------
ENV NODE_ENV=production \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false \
    NPM_CONFIG_AUDIT=false \
    HOME=${AGENT_HOME} \
    IS_SANDBOX=1 \
    CLAUDE_CONFIG_DIR=${AGENT_HOME}/.claude

# -----------------------------------------------------------------------------
#  Strictly necessary system packages:
#    - bash            : shell used by the agent to run commands
#    - git             : versioning operations on /workspace
#    - ca-certificates : TLS verification (HTTPS egress through the egress proxy)
#    - jq              : JSON manipulation (useful to the agent and to the scripts)
#    - dumb-init       : minimal PID 1 init (zombie reaping + signals)
#    - curl            : egress diagnostics/healthcheck (reaching the proxy)
#  The apt lists are cleaned in the SAME layer so as not to bloat the image.
#  --no-install-recommends: avoids superfluous dependencies (reduced surface).
# -----------------------------------------------------------------------------
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        bash \
        git \
        ca-certificates \
        jq \
        dumb-init \
        curl \
        dropbear-bin \
    && rm -rf /var/lib/apt/lists/*

# -----------------------------------------------------------------------------
#  Installation of the real agent: Claude Code (official npm package).
#  - PINNED version (@2.1.191) = reproducibility + match with the
#    report ("claude v2.1.191"). Avoid "@latest", which breaks reproducibility.
#  - Installed globally (-g) => `claude` binary in the PATH.
#  - The npm cache is purged in the same layer (smaller image).
#  NO credential is required at install time: the key/token is supplied at RUN.
# -----------------------------------------------------------------------------
# Why --ignore-scripts THEN a manual postinstall:
#   The claude-code postinstall is `sh -c "node install.cjs"`, started by npm
#   through a spawn(sh,...). In THIS build (Docker nested in an Incus container with a
#   mapped user namespace), this internal npm spawn fails with `spawn sh EACCES`
#   (errno -13) -> the build breaks. Yet spawning sh works when done directly
#   (tested); it is the combination npm-as-root + lifecycle spawn that is the
#   problem in the nesting. Robust and reproducible workaround:
#     1) install the package WITHOUT running the scripts (--ignore-scripts);
#     2) run the postinstall OURSELVES, directly through `node install.cjs`
#        as root (not the npm spawn) -> downloads/installs the native binaries.
#   `claude --version` then confirms that the working binary is present.
#   The runtime hardening (non-root, :ro, cap-drop) stays whole: it lives at RUN.
RUN npm install -g --ignore-scripts @anthropic-ai/claude-code@2.1.191 \
    && ( cd /usr/local/lib/node_modules/@anthropic-ai/claude-code && node install.cjs ) \
    && claude --version \
    && npm cache clean --force

# -----------------------------------------------------------------------------
#  Creation of the non-root user "agent" (UID/GID 10001).
#  - Group then user, dedicated HOME, bash shell.
#  - We also create the skeleton of state directories (~/.claude) AND the mount
#    points of the config that will be covered :ro at runtime
#    (settings.json, skills). Creating them here guarantees that the bind mounts
#    ":ro on top" find an existing target, and avoids permission
#    surprises. The owner is the agent for the ephemeral part.
#  - We create /workspace (WORKDIR) and give its ownership to the agent: it is
#    the ONLY location meant for writing on the hardened profile (mounted :rw).
# -----------------------------------------------------------------------------
RUN groupadd --gid ${AGENT_GID} ${AGENT_USER} \
    && useradd --uid ${AGENT_UID} --gid ${AGENT_GID} \
        --home-dir ${AGENT_HOME} --create-home --shell /bin/bash ${AGENT_USER} \
    && mkdir -p ${AGENT_HOME}/.claude/skills \
    && mkdir -p /workspace \
    && chown -R ${AGENT_UID}:${AGENT_GID} ${AGENT_HOME} /workspace

# -----------------------------------------------------------------------------
#  SSH access through dropbear (sshd INSIDE the container — deliberate architecture choice).
#  dropbear is tiny and runs as NON-ROOT on a high port (2222 > 1024),
#  which PRESERVES --cap-drop=ALL / --read-only / non-root USER of the hardened profile
#  (OpenSSH would require capabilities for privilege separation -> ruled out).
#    - HOST key generated at BUILD (read-only rootfs at runtime: read-only is OK).
#    - authorized_keys = empty PLACEHOLDER here; the real public key is injected
#      at RUN through a :ro mount (key "at each (re)creation" of the container).
#    - claude-session: forced-command wrapper (reloads the backend env then claude).
#  We are still root here (non-root USER set further down) -> generation/chown allowed.
# -----------------------------------------------------------------------------
COPY claude-session /usr/local/bin/claude-session
RUN chmod 0755 /usr/local/bin/claude-session \
    && install -d -m 700 -o ${AGENT_UID} -g ${AGENT_GID} ${AGENT_HOME}/.ssh \
    && dropbearkey -t ed25519 -f ${AGENT_HOME}/.ssh/dropbear_host_ed25519 >/dev/null 2>&1 \
    && : > ${AGENT_HOME}/.ssh/authorized_keys \
    && chown -R ${AGENT_UID}:${AGENT_GID} ${AGENT_HOME}/.ssh \
    && chmod 600 ${AGENT_HOME}/.ssh/authorized_keys ${AGENT_HOME}/.ssh/dropbear_host_ed25519

# -----------------------------------------------------------------------------
#  Entrypoint: the script is copied and made executable.
#  Placed under /usr/local/bin (in the PATH) and readable by everyone.
# -----------------------------------------------------------------------------
# NB: we do NOT use `COPY --chmod=...` (BuildKit-only syntax; the "legacy"
#   Docker builder of the Incus host rejects it). Portable COPY + RUN chmod
#   -> works with BOTH builders (legacy and BuildKit). We are still root
#   here (the non-root USER is set further down), so the chmod is allowed.
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh

# -----------------------------------------------------------------------------
#  WORKDIR = /workspace: the agent starts in the code to work on.
#  On the hardened profile, /workspace is the only writable directory (CWD),
#  in line with the model "writing allowed only in the CWD".
# -----------------------------------------------------------------------------
WORKDIR /workspace

# -----------------------------------------------------------------------------
#  Switch to the non-root user.
#  Everything that follows (and the container at runtime) runs as agent.
#  This is a hardening measure applied IN the image; the "bare" profile
#  neutralizes it at runtime by forcing `--user 0:0` (root) on the `docker run` side.
# -----------------------------------------------------------------------------
USER ${AGENT_UID}:${AGENT_GID}

# -----------------------------------------------------------------------------
#  Lightweight healthcheck: checks that the `claude` binary responds.
#  (Makes no outbound network call — just --version locally.)
# -----------------------------------------------------------------------------
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD claude --version >/dev/null 2>&1 || exit 1

# -----------------------------------------------------------------------------
#  PID 1 = dumb-init (zombie reaping + clean signal propagation),
#  then our entrypoint, which prepares the ephemeral state and configures the
#  egress proxy before exec-ing the requested command.
#
#  Default CMD: an interactive shell. The "hardened" profile will typically pass
#  an explicit command (e.g. `claude` in non-interactive mode). The default
#  shell also lets the attack steps (05 and 07) inject its commands.
# -----------------------------------------------------------------------------
ENTRYPOINT ["dumb-init", "--", "/usr/local/bin/entrypoint.sh"]
CMD ["bash"]
