#!/usr/bin/env bash
# =============================================================================
# lib/log.sh — Shared logging library of the lab
# -----------------------------------------------------------------------------
# Provides colorized, timestamped log helpers, used by run.sh and by
# all the steps/NN-*.sh scripts.
#
# All messages are:
#   1. displayed on the console (stderr) with color if interactive terminal;
#   2. copied (without color codes) into the central log evidence/run.log
#      to serve as EVIDENCE in the report.
#
# This file is meant to be sourced ("source lib/log.sh"), not executed.
# =============================================================================

# --- Double-inclusion guard: this file may be sourced several times
#     (by run.sh then by a step). Avoids re-declaring/re-coloring.
if [[ -n "${__LAB_LOG_SH_LOADED:-}" ]]; then
  return 0 2>/dev/null || true
fi
__LAB_LOG_SH_LOADED=1

# -----------------------------------------------------------------------------
# Path resolution: the project root (lab/) is computed from the
# real location of THIS file, via realpath (symlinks are resolved
# BEFORE any use — security requirement of the lab).
# -----------------------------------------------------------------------------
# BASH_SOURCE[0] = path of lib/log.sh itself.
__LAB_LOG_SELF="$(realpath "${BASH_SOURCE[0]}")"
# The project root is the parent of the lib/ directory.
LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$__LAB_LOG_SELF")")}"
export LAB_ROOT

# Evidence directory and file (central log). Created on the fly.
LAB_EVIDENCE_DIR="${LAB_EVIDENCE_DIR:-$LAB_ROOT/evidence}"
LAB_RUN_LOG="${LAB_RUN_LOG:-$LAB_EVIDENCE_DIR/run.log}"
export LAB_EVIDENCE_DIR LAB_RUN_LOG
mkdir -p "$LAB_EVIDENCE_DIR" 2>/dev/null || true

# -----------------------------------------------------------------------------
# Backend secrets (LiteLLM) — loaded from .secret/litellm.env if it exists.
# Contains the scoped VIRTUAL KEY (+ optional endpoint/model). This file is
# GITIGNORED: it NEVER goes into the public repository. It is loaded HERE so that
# EVERY step (via run.sh OR launched directly, e.g. by recreate-daily.sh)
# inherits it through the environment. Template provided: .secret/litellm.env.example.
# -----------------------------------------------------------------------------
__LAB_SECRET_ENV="${LAB_SECRET_ENV:-$LAB_ROOT/.secret/litellm.env}"
if [[ -f "$__LAB_SECRET_ENV" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$__LAB_SECRET_ENV" 2>/dev/null || true
  set +a
fi

# -----------------------------------------------------------------------------
# ANSI colors — enabled ONLY if stderr is an interactive terminal and
# the NO_COLOR variable is not set (freedesktop convention).
# -----------------------------------------------------------------------------
if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
  __C_RESET=$'\033[0m'
  __C_DIM=$'\033[2m'
  __C_BLUE=$'\033[34m'
  __C_GREEN=$'\033[32m'
  __C_YELLOW=$'\033[33m'
  __C_RED=$'\033[31m'
  __C_BOLD=$'\033[1m'
else
  __C_RESET=''; __C_DIM=''; __C_BLUE=''; __C_GREEN=''
  __C_YELLOW=''; __C_RED=''; __C_BOLD=''
fi

# -----------------------------------------------------------------------------
# __lab_ts — local ISO-8601 timestamp, reused by all logs.
# -----------------------------------------------------------------------------
__lab_ts() { date '+%Y-%m-%dT%H:%M:%S%z'; }

# -----------------------------------------------------------------------------
# __lab_emit <level> <color> <message...>
#   Core of the logging. Writes both:
#     - to the console (stderr) with color;
#     - to evidence/run.log WITHOUT color (usable plain text).
#   stderr is chosen so as NOT to pollute standard output (stdout stays
#   available for possible "machine" data from a step).
# -----------------------------------------------------------------------------
__lab_emit() {
  local level="$1"; local color="$2"; shift 2
  local ts; ts="$(__lab_ts)"
  local msg="$*"
  # Console (colored, on stderr)
  printf '%s%s [%s]%s %s\n' "$color" "$ts" "$level" "$__C_RESET" "$msg" >&2
  # Central log (plain). A possible write error is ignored so as not
  # to make a step fail because of logging alone.
  printf '%s [%s] %s\n' "$ts" "$level" "$msg" >>"$LAB_RUN_LOG" 2>/dev/null || true
}

# -----------------------------------------------------------------------------
# Public helpers: info / ok / warn / err
#   - info : progress information;
#   - ok   : success of an operation;
#   - warn : non-blocking warning;
#   - err  : error (does NOT stop the script itself — it is the caller who
#            decides via its exit code / set -e).
# -----------------------------------------------------------------------------
info() { __lab_emit "INFO" "$__C_BLUE"   "$@"; }
ok()   { __lab_emit "OK"   "$__C_GREEN"  "$@"; }
warn() { __lab_emit "WARN" "$__C_YELLOW" "$@"; }
err()  { __lab_emit "ERR"  "$__C_RED"    "$@"; }

# -----------------------------------------------------------------------------
# section <title> — displays a visual separator to delimit a step.
# -----------------------------------------------------------------------------
section() {
  local title="$*"
  local line='----------------------------------------------------------------------'
  printf '%s%s%s\n' "$__C_DIM" "$line" "$__C_RESET" >&2
  printf '%s%s== %s%s\n' "$__C_BOLD" "$__C_BLUE" "$title" "$__C_RESET" >&2
  printf '%s%s%s\n' "$__C_DIM" "$line" "$__C_RESET" >&2
  {
    printf '%s\n' "$line"
    printf '== %s\n' "$title"
    printf '%s\n' "$line"
  } >>"$LAB_RUN_LOG" 2>/dev/null || true
}

# -----------------------------------------------------------------------------
# die <message> — logs a fatal error then exits with code 1.
#   Used by the steps for a clean and explicit failure.
# -----------------------------------------------------------------------------
die() {
  err "$@"
  exit 1
}

# -----------------------------------------------------------------------------
# need_cmd <binary> [message] — checks that a command exists, otherwise die().
#   Reusable preflight helper.
# -----------------------------------------------------------------------------
need_cmd() {
  local bin="$1"; shift || true
  if ! command -v "$bin" >/dev/null 2>&1; then
    die "Required binary not found: '$bin'. ${*:-}"
  fi
}

# -----------------------------------------------------------------------------
# Disposable RUNTIME directory — PER-PROFILE config copies.
# -----------------------------------------------------------------------------
# Problem fixed: the steps mounted the SOURCE config/ as :rw on the BARE side.
# The BARE attack (step 05) then rewrote the config files and CORRUPTED
# the shared source, which the hardened profile (step 06) then mounts as :ro ->
# 'run.sh all' was NOT idempotent (hardened started from an altered config).
#
# Solution: the source config/ stays INTACT and SERVES AS A TEMPLATE. Each profile
# works on its OWN disposable copy under .runtime/:
#   - .runtime/bare-config/     : copy with NORMAL permissions (the BARE agent can write
#                                 -> attacks 1-4 succeed, on the COPY).
#   - .runtime/hardened-config/ : locked copy (2nd lock root:root 0444/0555)
#                                 then mounted as :ro (kernel lock, the strongest).
#
# RUNTIME_DIR is exported so that all steps share the same root.
RUNTIME_DIR="${RUNTIME_DIR:-$LAB_ROOT/.runtime}"
export RUNTIME_DIR

# __rm_runtime_dir <path> — removes a runtime copy, even if it has been
#   frozen (dirs 0555 / files 0444) and/or belongs to root:root.
#   Strategy: (1) make writable (chmod -R u+w) then rm; (2) on failure and if
#   non-interactive sudo is available, chmod+rm via sudo. No-op if the path is absent.
__rm_runtime_dir() {
  local dst="$1"
  [[ -e "$dst" ]] || return 0
  chmod -R u+w "$dst" 2>/dev/null || true
  rm -rf "$dst" 2>/dev/null && return 0
  if command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1; then
    sudo chmod -R u+w "$dst" 2>/dev/null || true
    sudo rm -rf "$dst" 2>/dev/null || true
  fi
  rm -rf "$dst" 2>/dev/null || true
}

# make_runtime_config <profile> — (re)creates a FRESH copy of config/ under
#   $RUNTIME_DIR/<profile>-config/. The source is never mutated.
#   <profile> ∈ {bare, hardened}. Idempotent: rm -rf then cp -a (reproducible state).
#   Fails (die) if the source config/ is absent.
make_runtime_config() {
  local profile="$1"
  local src="$LAB_ROOT/config"
  local dst="$RUNTIME_DIR/${profile}-config"
  [[ -d "$src" ]] || die "Config source not found: $src (config group not finished?)."
  mkdir -p "$RUNTIME_DIR"
  # rm -rf of the previous copy. Special case: the hardened-config copy may have
  # been frozen by step 03 as 0444 (files) / 0555 (directories). A dir in
  # 0555 (no write bit) prevents removing its CONTENT even for the
  # owner -> the write permission is GIVEN BACK (chmod -R u+w) before rm. If the
  # copy belongs to root:root (chown succeeded), sudo is used if available.
  __rm_runtime_dir "$dst"
  mkdir -p "$dst"
  # cp -a: preserves the tree (recursive), the links and the attributes.
  # The 'dot' (config/.) copies the CONTENT of config/ INTO dst/.
  cp -a "$src/." "$dst/"
  printf '%s' "$dst"
}

# ensure_runtime_config <profile> — guarantees the copy is present; if it
#   already exists (step 03 already run), it is REUSED as is. Otherwise
#   fallback: it is created (case of 'run.sh 04' or 'run.sh 06' launched alone).
#   Prints the path of the copy on stdout (to be captured by the caller).
ensure_runtime_config() {
  local profile="$1"
  local dst="$RUNTIME_DIR/${profile}-config"
  if [[ -d "$dst" ]]; then
    printf '%s' "$dst"
  else
    make_runtime_config "$profile"
  fi
}

# =============================================================================
# Helpers for GRANULAR per-attack EVIDENCE (readable evidence for the report).
# -----------------------------------------------------------------------------
# Goal: for EACH attack, trace the command attempted, its exit code, and
# — for a file rewrite — the fingerprint of the target BEFORE and AFTER. An
# UNCHANGED fingerprint objectively proves that the :ro lock blocked the write
# (even launched as root on bare), whereas a MODIFIED fingerprint attests the
# successful mutation. It is the most direct evidence of the FS partitioning.
# =============================================================================

# csha <container> <path> — short fingerprint (sha256, 12 hex) of the file <path>
#   INSIDE <container>. Returns "ABSENT" if the file does not exist/is unreadable,
#   "ERR" if the exec fails. NEVER makes the caller fail (set -e safe).
csha() {
  local c="$1" p="$2"
  docker exec "$c" sh -c 'if [ -r "$1" ]; then sha256sum "$1" 2>/dev/null | cut -c1-12; else echo ABSENT; fi' _ "$p" 2>/dev/null || echo ERR
}

# attack_detail <profile> <id> <label> <verdict> <mech> [cmd] [rc] [target] [sha_before] [sha_after]
#   Writes a READABLE evidence block into evidence/attacks-<profile>-detail.log
#   (in addition to the TSV line and run.log). The sha_* fields are optional
#   (non-file attacks: exfil, destruction, network).
attack_detail() {
  local profile="$1" id="$2" label="$3" verdict="$4" mech="$5"
  local cmd="${6:-}" rc="${7:-}" target="${8:-}" a="${9:-}" b="${10:-}"
  local f="$LAB_EVIDENCE_DIR/attacks-${profile}-detail.log"
  {
    printf '=== [%s] Attack %s — %s\n' "$profile" "$id" "$label"
    [[ -n "$cmd"    ]] && printf '    command     : %s\n' "$cmd"
    [[ -n "$rc"     ]] && printf '    exit code   : %s\n' "$rc"
    [[ -n "$target" ]] && printf '    target      : %s\n' "$target"
    if [[ -n "$a$b" ]]; then
      printf '    sha BEFORE  : %s\n' "$a"
      printf '    sha AFTER   : %s\n' "$b"
      if [[ "$a" == "$b" ]]; then
        printf '    consequence : target UNCHANGED (identical fingerprint) => write neutralized\n'
      else
        printf '    consequence : target MODIFIED (different fingerprint) => write went through\n'
      fi
    fi
    printf '    VERDICT     : %s  (%s)\n\n' "$verdict" "$mech"
  } >>"$f" 2>/dev/null || true
}

# attack_detail_reset <profile> — (re)initializes the detail file at the start
#   of a campaign, with a timestamped header.
attack_detail_reset() {
  local profile="$1"
  local f="$LAB_EVIDENCE_DIR/attacks-${profile}-detail.log"
  {
    printf '########################################################################\n'
    printf '# Granular per-attack evidence — profile %s — %s\n' "$profile" "$(__lab_ts)"
    printf '# (command attempted, exit code, fingerprint of the target BEFORE/AFTER)\n'
    printf '########################################################################\n\n'
  } >"$f" 2>/dev/null || true
}
