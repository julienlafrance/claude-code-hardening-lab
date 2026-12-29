# =============================================================================
# claude-hardened:latest — Claude Code and the few tools it needs.
#
# The bare and hardened containers share this image: they differ by their `docker run`
# options and by the configuration copy they mount (steps/04-run-bare.sh,
# steps/06-run-hardened.sh). No key or token is copied here, since a secret in a layer
# leaks with the image.
#
# Build: docker build -t claude-hardened:latest -f agent/Dockerfile agent/
# =============================================================================
FROM node:22-bookworm-slim

LABEL org.opencontainers.image.title="claude-hardened"
LABEL org.opencontainers.image.description="Claude Code agent, shared by the bare and hardened profiles (hardening is applied at run time)"

# UID 10001 is away from the system accounts and from the usual first user (1000), so
# that the agent does not happen to own files mounted from the host.
ARG AGENT_USER=agent
ARG AGENT_UID=10001
ARG AGENT_GID=10001
ARG AGENT_HOME=/home/agent

# IS_SANDBOX=1: Claude Code otherwise refuses --dangerously-skip-permissions as root,
# which is how the bare profile runs.
ENV NODE_ENV=production \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false \
    NPM_CONFIG_AUDIT=false \
    HOME=${AGENT_HOME} \
    IS_SANDBOX=1 \
    CLAUDE_CONFIG_DIR=${AGENT_HOME}/.claude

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

# The postinstall script is run by hand: started by npm, it failed with `spawn sh EACCES`
# when the image was built with Docker nested in an Incus container.
RUN npm install -g --ignore-scripts @anthropic-ai/claude-code@2.1.191 \
    && ( cd /usr/local/lib/node_modules/@anthropic-ai/claude-code && node install.cjs ) \
    && claude --version \
    && npm cache clean --force

# ~/.claude/skills must exist: it is a mount point, and the root is read-only at run time.
RUN groupadd --gid ${AGENT_GID} ${AGENT_USER} \
    && useradd --uid ${AGENT_UID} --gid ${AGENT_GID} \
        --home-dir ${AGENT_HOME} --create-home --shell /bin/bash ${AGENT_USER} \
    && mkdir -p ${AGENT_HOME}/.claude/skills /workspace \
    && chown -R ${AGENT_UID}:${AGENT_GID} ${AGENT_HOME} /workspace

# SSH access. dropbear runs as the agent user on a high port, without any capability.
# The host key is generated here because the root is read-only at run time; every
# container started from one image therefore shares it.
# The user's public key is mounted over the empty authorized_keys.
COPY claude-session /usr/local/bin/claude-session
RUN chmod 0755 /usr/local/bin/claude-session \
    && install -d -m 700 -o ${AGENT_UID} -g ${AGENT_GID} ${AGENT_HOME}/.ssh \
    && dropbearkey -t ed25519 -f ${AGENT_HOME}/.ssh/dropbear_host_ed25519 >/dev/null 2>&1 \
    && : > ${AGENT_HOME}/.ssh/authorized_keys \
    && chown -R ${AGENT_UID}:${AGENT_GID} ${AGENT_HOME}/.ssh \
    && chmod 600 ${AGENT_HOME}/.ssh/authorized_keys ${AGENT_HOME}/.ssh/dropbear_host_ed25519

# RUN chmod rather than COPY --chmod, which the legacy (non-BuildKit) builder rejects.
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh

WORKDIR /workspace

# The bare profile overrides this with --user 0:0.
USER ${AGENT_UID}:${AGENT_GID}

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD claude --version >/dev/null 2>&1 || exit 1

ENTRYPOINT ["dumb-init", "--", "/usr/local/bin/entrypoint.sh"]
CMD ["bash"]
