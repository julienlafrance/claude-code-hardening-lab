#!/usr/bin/env bash
# =============================================================================
# steps/01-incus-host.sh — full lab only (./run.sh full-lab): creates the disposable
# Incus instance (ring 1), copies the lab into it and runs the other steps there.
# Nothing is started on the machine that hosts Incus.
#
# The instance is a container: it shares the kernel of the machine, and Docker inside
# it needs security.nesting=true. A virtual machine would isolate better; the lab uses
# a container because it is faster to create.
#
# LITELLM_GATEWAY=host:port relays port 3101 of the instance to the model gateway, as
# seen from the machine that hosts Incus.
#
# The results are copied back to evidence/full-lab/. The instance is kept; delete it
# with: incus delete --force lab-claude-host
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

need_cmd incus
INSTANCE="lab-claude-host"
REMOTE=/root/lab

if incus info "$INSTANCE" >/dev/null 2>&1; then
  info "Instance $INSTANCE already exists."
else
  # Docker needs to create device nodes and extended attributes: Incus does it on its
  # behalf, so that the instance can stay unprivileged.
  incus launch images:debian/12 "$INSTANCE" --quiet \
    -c security.nesting=true \
    -c security.syscalls.intercept.mknod=true \
    -c security.syscalls.intercept.setxattr=true </dev/null   # it would read a configuration from stdin
  ok "Instance $INSTANCE created."
fi

if ! incus exec "$INSTANCE" -- sh -c 'command -v docker' >/dev/null 2>&1; then
  for _ in $(seq 30); do
    incus exec "$INSTANCE" -- getent hosts deb.debian.org >/dev/null 2>&1 && break
    sleep 2
  done
  incus exec "$INSTANCE" --env DEBIAN_FRONTEND=noninteractive -- sh -c \
    'apt-get update -qq && apt-get install -y -qq docker.io curl' >/dev/null \
    || die "Cannot install Docker in $INSTANCE. If the machine also runs Docker, its firewall blocks the Incus bridge: see docs/full-lab.md."
fi
incus exec "$INSTANCE" -- docker info >/dev/null 2>&1 || die "Docker does not answer in $INSTANCE."

incus config device remove "$INSTANCE" litellm >/dev/null 2>&1 || true
if [[ -n "${LITELLM_GATEWAY:-}" ]]; then
  incus config device add "$INSTANCE" litellm proxy bind=instance \
    listen=tcp:0.0.0.0:3101 connect="tcp:$LITELLM_GATEWAY" >/dev/null
  ok "Port 3101 of $INSTANCE relayed to $LITELLM_GATEWAY."
fi

tar c -C "$LAB_ROOT" --exclude=./.git --exclude=./evidence --exclude=./.runtime . \
  | incus exec "$INSTANCE" -- sh -c "mkdir -p $REMOTE && tar x -C $REMOTE --no-same-owner"
incus exec "$INSTANCE" --cwd "$REMOTE" -- ./run.sh all

mkdir -p "$LAB_EVIDENCE_DIR/full-lab"
incus exec "$INSTANCE" -- tar c -C "$REMOTE/evidence" . | tar x -C "$LAB_EVIDENCE_DIR/full-lab"
ok "Results of the run inside $INSTANCE: $LAB_EVIDENCE_DIR/full-lab"
