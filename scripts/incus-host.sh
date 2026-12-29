#!/usr/bin/env bash
# =============================================================================
# scripts/incus-host.sh — Provisioning of the DISPOSABLE HOST (ring 1).
# -----------------------------------------------------------------------------
# Creates a disposable Incus LXC CONTAINER named "lab-claude-host" from
# the image "images:debian/12", configured for NESTED Docker
# (security.nesting=true), installs Docker in it, and takes a 'clean' snapshot.
#
# 2-ring architecture:
#   - Ring 1 = THIS disposable LXC container (kernel SHARED with the host ->
#     LIGHTER but LESS SAFE). This is what is IMPLEMENTED.
#   - DOCUMENTED ideal = an Incus VM (KVM) -> DEDICATED kernel -> real kernel
#     isolation (heavier, safer). See the variant in the comment below.
#
# >>> VM VARIANT (recommended in production, NOT used here because heavier):
#       incus launch images:debian/12 lab-claude-host --vm \
#         -c limits.cpu=4 -c limits.memory=8GiB
#     A VM ships its OWN kernel through KVM: even an escape from the Docker
#     container (ring 2) does NOT give the kernel of the real host. This is the
#     isolation to recommend in the report. We stay on LXC here to iterate fast,
#     and because the subject of this lab is the Docker hardening (ring 2).
#
# Subcommands: create | restore | destroy | status | exec
#   create   : creates the instance (idempotent), installs Docker, 'clean' snapshot.
#   restore  : restores the 'clean' snapshot (puts the host back in its initial state).
#   destroy  : destroys the instance (incus delete --force) -> no trace.
#   status   : shows the state of the instance.
#   exec ... : runs a command in the instance (debug helper).
#
# Idempotent: 'create' restarts cleanly if the instance already exists.
# =============================================================================

set -euo pipefail

# Root + shared log.
LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

# --- Authoritative constants. ---------------
INCUS_INSTANCE="${INCUS_INSTANCE:-lab-claude-host}"
INCUS_IMAGE="${INCUS_IMAGE:-images:debian/12}"
INCUS_SNAPSHOT="${INCUS_SNAPSHOT:-clean}"

# -----------------------------------------------------------------------------
# _need_incus — checks that incus is available (otherwise explicit die).
# -----------------------------------------------------------------------------
_need_incus() {
  command -v incus >/dev/null 2>&1 || die "incus not found: cannot provision ring 1. (Hint: SKIP_INCUS=1 to stay on the current host.)"
}

# -----------------------------------------------------------------------------
# _instance_exists — true if the instance already exists.
# -----------------------------------------------------------------------------
_instance_exists() {
  incus info "$INCUS_INSTANCE" >/dev/null 2>&1
}

# -----------------------------------------------------------------------------
# _instance_running — true if the instance is started.
# -----------------------------------------------------------------------------
_instance_running() {
  grep -qi RUNNING < <(incus list "$INCUS_INSTANCE" --format csv -c s 2>/dev/null)
}

# -----------------------------------------------------------------------------
# _wait_network — waits until the instance has network access (DNS/HTTP) before
#   installing packages. Bounded loop (no forbidden "bare" foreground sleep:
#   here we are in a step started by run.sh, sleep is legitimate).
# -----------------------------------------------------------------------------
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

# -----------------------------------------------------------------------------
# create — creates the disposable LXC instance, configures it for nested Docker,
#          installs Docker, and takes the 'clean' snapshot. Idempotent.
# -----------------------------------------------------------------------------
create() {
  _need_incus

  if _instance_exists; then
    info "Instance '$INCUS_INSTANCE' already present: making sure it is running."
    if ! _instance_running; then
      incus start "$INCUS_INSTANCE"
    fi
  else
    info "Creating the disposable LXC instance '$INCUS_INSTANCE' from $INCUS_IMAGE..."
    # security.nesting=true: allows NESTED Docker in the LXC container.
    # security.syscalls.intercept.mknod / setxattr: useful so that nested
    #   Docker can create device nodes / set xattrs (overlayfs) without
    #   needing --privileged. This is Incus's "clean" interception.
    incus launch "$INCUS_IMAGE" "$INCUS_INSTANCE" \
      -c security.nesting=true \
      -c security.syscalls.intercept.mknod=true \
      -c security.syscalls.intercept.setxattr=true
    ok "Instance '$INCUS_INSTANCE' created and started."
  fi

  _wait_network

  # --- Installation of Docker INSIDE the instance (idempotent). -------------
  # We first check whether docker is already there (idempotent rerun).
  if incus exec "$INCUS_INSTANCE" -- sh -c 'command -v docker >/dev/null 2>&1'; then
    ok "Docker already installed in '$INCUS_INSTANCE'."
  else
    info "Installing Docker in '$INCUS_INSTANCE' (official Debian repository)..."
    # Installation script pushed into the instance then executed.
    # We use the 'docker.io' package of Debian 12: sufficient for the lab and
    # simpler/more robust than the upstream repository (no external key to manage).
    incus exec "$INCUS_INSTANCE" -- sh -eu -c '
      export DEBIAN_FRONTEND=noninteractive
      apt-get update -qq
      apt-get install -y -qq docker.io ca-certificates >/dev/null
      systemctl enable --now docker >/dev/null 2>&1 || service docker start || true
    '
    ok "Docker installed in '$INCUS_INSTANCE'."
  fi

  # --- Check: the Docker daemon responds INSIDE the instance. ---------------
  if incus exec "$INCUS_INSTANCE" -- docker info >/dev/null 2>&1; then
    ok "Docker daemon operational in '$INCUS_INSTANCE' (nested Docker OK)."
  else
    die "Nested Docker NOT operational in '$INCUS_INSTANCE' (docker info failed)."
  fi

  # --- 'clean' snapshot: restorable initial state. --------------------------
  if grep -q "^  $INCUS_SNAPSHOT " < <(incus info "$INCUS_INSTANCE" 2>/dev/null); then
    info "Snapshot '$INCUS_SNAPSHOT' already present (kept)."
  else
    info "Creating the snapshot '$INCUS_SNAPSHOT'..."
    incus snapshot "$INCUS_INSTANCE" "$INCUS_SNAPSHOT"
    ok "Snapshot '$INCUS_SNAPSHOT' created (can be restored with 'restore')."
  fi

  ok "Disposable Incus host ready: $INCUS_INSTANCE"
}

# -----------------------------------------------------------------------------
# restore — restores the 'clean' snapshot (puts the host back in its post-create state).
# -----------------------------------------------------------------------------
restore() {
  _need_incus
  _instance_exists || die "Instance '$INCUS_INSTANCE' absent: nothing to restore."
  info "Restoring the snapshot '$INCUS_SNAPSHOT' of '$INCUS_INSTANCE'..."
  incus restore "$INCUS_INSTANCE" "$INCUS_SNAPSHOT"
  ok "Instance restored to the state '$INCUS_SNAPSHOT'."
}

# -----------------------------------------------------------------------------
# destroy — destroys the disposable instance (--force). Idempotent (no-op if absent).
# -----------------------------------------------------------------------------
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

# -----------------------------------------------------------------------------
# status — shows the state of the instance.
# -----------------------------------------------------------------------------
status() {
  _need_incus
  if _instance_exists; then
    incus list "$INCUS_INSTANCE"
  else
    info "Instance '$INCUS_INSTANCE' absent."
  fi
}

# -----------------------------------------------------------------------------
# exec ... — runs an arbitrary command in the instance (debug).
# -----------------------------------------------------------------------------
do_exec() {
  _need_incus
  _instance_exists || die "Instance '$INCUS_INSTANCE' absent."
  incus exec "$INCUS_INSTANCE" -- "$@"
}

# -----------------------------------------------------------------------------
# Dispatch.
# -----------------------------------------------------------------------------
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
