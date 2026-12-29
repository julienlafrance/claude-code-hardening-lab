#!/usr/bin/env bash
# =============================================================================
# steps/03-config-perms.sh [both|hardened] — prepares the disposable configuration
# copies under .runtime/ (see lib/log.sh for why copies are needed).
# -----------------------------------------------------------------------------
#   bare-config/      normal permissions: the attacks rewrite this copy;
#   hardened-config/  files 0444, directories 0555, owner root:root if possible.
#
# On the hardened profile this is a second lock, in case a `:ro` flag is forgotten.
# The read-only mount (step 06) is the first one, and holds even against root.
#
# Changing the owner needs root or non-interactive sudo; without them the step warns
# and goes on. Step 06 copies the project settings and skills once more, as the
# current user: with sudo, those two are therefore mode 0444 but not root:root.
# =============================================================================

set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

CONFIG_DIR="$LAB_ROOT/config"
[[ -d "$CONFIG_DIR" ]] || die "Config directory not found: $CONFIG_DIR (config group not finished?)"

# Profile(s) to (re)generate: "both" (default, run.sh flow), or "hardened" alone.
# The anti-persistence recreation (scripts/recreate-daily.sh) calls "hardened" so as
# NOT to regenerate the bare-config copy WHILE the BARE container is running: otherwise
# the inodes that the BARE binds point to would be deleted/recreated, breaking its
# mounts (attack 3 on BARE would falsely become BLOCKED).
PROFILE_ARG="${1:-both}"

# -----------------------------------------------------------------------------
# 1) BARE COPY — NORMAL permissions (lets the attacks succeed on the COPY, not
#    on the source). A fresh copy is (re)created for a reproducible state.
#    SKIPPED if only the hardened profile is (re)generated (BARE already launched).
# -----------------------------------------------------------------------------
if [[ "$PROFILE_ARG" != "hardened" ]]; then
  info "Preparing the disposable BARE copy (normal permissions) under .runtime/bare-config..."
  BARE_CONFIG="$(make_runtime_config bare)"
  ok "BARE copy ready: $BARE_CONFIG (normal permissions, modifiable by the BARE agent)."
else
  info "Profile 'hardened' alone: BARE copy left intact (BARE container possibly active)."
fi

# -----------------------------------------------------------------------------
# 2) HARDENED COPY — fresh copy THEN 2nd lock (root:root 0444/0555).
# -----------------------------------------------------------------------------
info "Preparing the disposable HARDENED copy under .runtime/hardened-config..."
HARDENED_CONFIG="$(make_runtime_config hardened)"

# -----------------------------------------------------------------------------
# Privilege selector for the chown root:root:
#   - already root         -> SUDO="" (direct operation);
#   - NON-INTERACTIVE sudo available (sudo -n true succeeds) -> SUDO="sudo";
#   - otherwise (no root, no sudo usable without a password) -> the chown
#     root is DISABLED (CAN_CHOWN_ROOT=0) and a clear WARN is LOGGED.
# The chmod 0444/0555, for its part, does NOT require root (the owner of the fresh
# COPY is the current user): it is ALWAYS applied without sudo.
# -----------------------------------------------------------------------------
SUDO=""
CAN_CHOWN_ROOT=1
if [[ "$(id -u)" -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1; then
    SUDO="sudo"
    info "Non-root execution: chown root:root via sudo (non-interactive available)."
  else
    CAN_CHOWN_ROOT=0
    warn "Neither root nor non-interactive sudo: the hardened copy keeps its current owner instead of root:root."
    warn "The 0444/0555 modes and the read-only mounts (step 06) still apply."
  fi
fi

# -----------------------------------------------------------------------------
# Lists of the TARGETS to lock, resolved ON THE hardened-config COPY.
# -----------------------------------------------------------------------------
FILE_TARGETS=(
  "$HARDENED_CONFIG/project-settings.json"
  "$HARDENED_CONFIG/project-CLAUDE.md"
  "$HARDENED_CONFIG/project-mcp.json"
  "$HARDENED_CONFIG/user-settings.json"
)
DIR_TARGETS=(
  "$HARDENED_CONFIG/project-skills"
  "$HARDENED_CONFIG/user-skills"
)

MISSING=0

# -----------------------------------------------------------------------------
# lock_file <path> — freezes a file as root:root 0444.
# -----------------------------------------------------------------------------
lock_file() {
  local f="$1"
  if [[ ! -e "$f" ]]; then
    err "Target MISSING: $f"
    MISSING=$((MISSING+1))
    return 0
  fi
  local rp; rp="$(realpath "$f")"
  # chmod does NOT require root (owner of the copy) -> without sudo.
  chmod 0444 "$rp" 2>/dev/null || warn "chmod 0444 impossible on $rp."
  # chown root:root requires root/sudo -> only if available.
  if [[ "$CAN_CHOWN_ROOT" -eq 1 ]]; then
    $SUDO chown root:root "$rp" 2>/dev/null || warn "chown root:root impossible on $rp (privileges?)"
    ok "Frozen 0444 root:root: $rp"
  else
    ok "Frozen 0444 (current owner; chown root skipped): $rp"
  fi
}

# -----------------------------------------------------------------------------
# lock_dir <path> — freezes a directory AND its content:
#   directories as 0555, files as 0444, all as root:root (recursive).
# -----------------------------------------------------------------------------
lock_dir() {
  local d="$1"
  if [[ ! -d "$d" ]]; then
    err "Directory target MISSING: $d"
    MISSING=$((MISSING+1))
    return 0
  fi
  local rp; rp="$(realpath "$d")"
  # Directories: 0555 (read + traversal). Files: 0444 (read-only).
  # chmod does NOT require root (owner of the copy) -> without sudo.
  find "$rp" -type d -exec chmod 0555 {} + 2>/dev/null || warn "chmod 0555 (dirs) impossible on $rp."
  find "$rp" -type f -exec chmod 0444 {} + 2>/dev/null || warn "chmod 0444 (files) impossible on $rp."
  # chown root:root requires root/sudo -> only if available.
  if [[ "$CAN_CHOWN_ROOT" -eq 1 ]]; then
    $SUDO chown -R root:root "$rp" 2>/dev/null || warn "chown -R root:root impossible on $rp (privileges?)"
    ok "Frozen recursively (dirs 0555 / files 0444) root:root: $rp/"
  else
    ok "Frozen recursively (dirs 0555 / files 0444; chown root skipped): $rp/"
  fi
}

info "Applying the 2nd lock (root owner + read-only permissions) on the HARDENED copy..."

for f in "${FILE_TARGETS[@]}"; do lock_file "$f"; done
for d in "${DIR_TARGETS[@]}"; do lock_dir  "$d"; done

# -----------------------------------------------------------------------------
# Final check (evidence for the report): the effective permissions of the
# locked HARDENED copy are listed.
# -----------------------------------------------------------------------------
info "Effective permissions of the HARDENED config targets:"
{
  for f in "${FILE_TARGETS[@]}"; do [[ -e "$f" ]] && ls -ld "$f"; done
  for d in "${DIR_TARGETS[@]}"; do [[ -d "$d" ]] && ls -ld "$d"; done
} 2>/dev/null | tee -a "$LAB_RUN_LOG" || true

if [[ "$MISSING" -gt 0 ]]; then
  die "Step 03: $MISSING config target(s) missing in the HARDENED copy (config group to be finished)."
fi

ok "Step 03: config copies ready (bare-config rw, hardened-config frozen) — source config/ intact."
