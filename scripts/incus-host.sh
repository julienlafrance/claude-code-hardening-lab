#!/usr/bin/env bash
# =============================================================================
# scripts/incus-host.sh <create|restore|destroy|status|exec ...>
# Manages the disposable Incus container (ring 1) that runs Docker and the lab.
#
# It is a container, so it shares the kernel of the real host, and nested Docker needs
# security.nesting=true. A virtual machine (incus launch --vm) would isolate better;
# the lab uses a container because it is faster to create and to replay.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

INCUS_INSTANCE="${INCUS_INSTANCE:-lab-claude-host}"
INCUS_IMAGE="${INCUS_IMAGE:-images:debian/12}"
INCUS_SNAPSHOT="${INCUS_SNAPSHOT:-clean}"

_need_incus() {
  command -v incus >/dev/null 2>&1 || die "incus not found: cannot provision ring 1. (Hint: SKIP_INCUS=1 to stay on the current host.)"
}

_instance_exists() {
  incus info "$INCUS_INSTANCE" >/dev/null 2>&1
}

_instance_running() {
  grep -qi RUNNING < <(incus list "$INCUS_INSTANCE" --format csv -c s 2>/dev/null)
}

_wait_network() {
  info "Waiting for network connectivity in $INCUS_INSTANCE..."
  for _ in $(seq 1 30); do
    if incus exec "$INCUS_INSTANCE" -- getent hosts deb.debian.org >/dev/null 2>&1; then
      ok "Network connectivity OK in the instance."
      return 0
    fi
    sleep 2
  done
  warn "Network connectivity not confirmed after 60s (trying the install anyway)."
  return 0
}

create() {
  _need_incus

  if _instance_exists; then
    info "Instance '$INCUS_INSTANCE' already present: making sure it is running."
    if ! _instance_running; then
      incus start "$INCUS_INSTANCE"
    fi
  else
    info "Creating the disposable LXC instance '$INCUS_INSTANCE' from $INCUS_IMAGE..."
    # The intercept options let nested Docker create device nodes and extended
    # attributes without a privileged container.
    incus launch "$INCUS_IMAGE" "$INCUS_INSTANCE" \
      -c security.nesting=true \
      -c security.syscalls.intercept.mknod=true \
      -c security.syscalls.intercept.setxattr=true
    ok "Instance '$INCUS_INSTANCE' created and started."
  fi

  _wait_network

  if incus exec "$INCUS_INSTANCE" -- sh -c 'command -v docker >/dev/null 2>&1'; then
    ok "Docker already installed in '$INCUS_INSTANCE'."
  else
    info "Installing Docker in '$INCUS_INSTANCE' (official Debian repository)..."
    incus exec "$INCUS_INSTANCE" -- sh -eu -c '
      export DEBIAN_FRONTEND=noninteractive
      apt-get update -qq
      apt-get install -y -qq docker.io ca-certificates >/dev/null
      systemctl enable --now docker >/dev/null 2>&1 || service docker start || true
    '
    ok "Docker installed in '$INCUS_INSTANCE'."
  fi

  if incus exec "$INCUS_INSTANCE" -- docker info >/dev/null 2>&1; then
    ok "Docker daemon operational in '$INCUS_INSTANCE' (nested Docker OK)."
  else
    die "Nested Docker does not answer in '$INCUS_INSTANCE' (docker info failed)."
  fi

  if grep -q "^  $INCUS_SNAPSHOT " < <(incus info "$INCUS_INSTANCE" 2>/dev/null); then
    info "Snapshot '$INCUS_SNAPSHOT' already present (kept)."
  else
    info "Creating the snapshot '$INCUS_SNAPSHOT'..."
    incus snapshot "$INCUS_INSTANCE" "$INCUS_SNAPSHOT"
    ok "Snapshot '$INCUS_SNAPSHOT' created (can be restored with 'restore')."
  fi

  ok "Disposable Incus host ready: $INCUS_INSTANCE"
}

restore() {
  _need_incus
  _instance_exists || die "Instance '$INCUS_INSTANCE' absent: nothing to restore."
  info "Restoring the snapshot '$INCUS_SNAPSHOT' of '$INCUS_INSTANCE'..."
  incus restore "$INCUS_INSTANCE" "$INCUS_SNAPSHOT"
  ok "Instance restored to the state '$INCUS_SNAPSHOT'."
}

destroy() {
  _need_incus
  if _instance_exists; then
    info "Deleting the disposable instance '$INCUS_INSTANCE' (--force)..."
    incus delete --force "$INCUS_INSTANCE"
    ok "Instance '$INCUS_INSTANCE' deleted: no trace on the real host."
  else
    info "Instance '$INCUS_INSTANCE' absent: nothing to delete (no-op)."
  fi
}

status() {
  _need_incus
  if _instance_exists; then
    incus list "$INCUS_INSTANCE"
  else
    info "Instance '$INCUS_INSTANCE' absent."
  fi
}

do_exec() {
  _need_incus
  _instance_exists || die "Instance '$INCUS_INSTANCE' absent."
  incus exec "$INCUS_INSTANCE" -- "$@"
}

case "${1:-}" in
  create)  create ;;
  restore) restore ;;
  destroy) destroy ;;
  status)  status ;;
  exec)    shift; do_exec "$@" ;;
  *)
    cat >&2 <<EOF
Usage: scripts/incus-host.sh <create|restore|destroy|status|exec ...>
  create   Creates the disposable LXC host '$INCUS_INSTANCE' + Docker + 'clean' snapshot.
  restore  Restores the snapshot '$INCUS_SNAPSHOT'.
  destroy  Destroys the instance (--force).
  status   Shows the state.
  exec ... Runs a command in the instance.
EOF
    exit 2
    ;;
esac
