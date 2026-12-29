#!/usr/bin/env bash
# =============================================================================
# lib/log.sh — sourced by run.sh and by every step: logging, backend settings,
# and the disposable per-profile copies of the agent configuration.
#
# Messages go to stderr and, without colour, to evidence/run.log.
# =============================================================================

if [[ -n "${__LAB_LOG_SH_LOADED:-}" ]]; then
  return 0 2>/dev/null || true
fi
__LAB_LOG_SH_LOADED=1

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
LAB_EVIDENCE_DIR="${LAB_EVIDENCE_DIR:-$LAB_ROOT/evidence}"
LAB_RUN_LOG="${LAB_RUN_LOG:-$LAB_EVIDENCE_DIR/run.log}"
RUNTIME_DIR="${RUNTIME_DIR:-$LAB_ROOT/.runtime}"
export LAB_ROOT LAB_EVIDENCE_DIR LAB_RUN_LOG RUNTIME_DIR
mkdir -p "$LAB_EVIDENCE_DIR" 2>/dev/null || true

# Gateway settings (scoped LiteLLM key, endpoint, model). Loaded here rather than in
# run.sh so that a step started on its own gets them too. The file is gitignored.
__LAB_SECRET_ENV="${LAB_SECRET_ENV:-$LAB_ROOT/.secret/litellm.env}"
if [[ -f "$__LAB_SECRET_ENV" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$__LAB_SECRET_ENV" 2>/dev/null || true
  set +a
fi

if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
  __C_RESET=$'\033[0m'; __C_DIM=$'\033[2m'; __C_BOLD=$'\033[1m'
  __C_BLUE=$'\033[34m'; __C_GREEN=$'\033[32m'; __C_YELLOW=$'\033[33m'; __C_RED=$'\033[31m'
else
  __C_RESET=''; __C_DIM=''; __C_BOLD=''
  __C_BLUE=''; __C_GREEN=''; __C_YELLOW=''; __C_RED=''
fi

# __lab_emit <level> <colour> <message...>
# stderr keeps stdout free for functions that return a value, such as make_runtime_config.
__lab_emit() {
  local level="$1" color="$2" ts; shift 2
  ts="$(date '+%Y-%m-%dT%H:%M:%S%z')"
  printf '%s%s [%s]%s %s\n' "$color" "$ts" "$level" "$__C_RESET" "$*" >&2
  printf '%s [%s] %s\n' "$ts" "$level" "$*" >>"$LAB_RUN_LOG" 2>/dev/null || true
}

info() { __lab_emit "INFO" "$__C_BLUE"   "$@"; }
ok()   { __lab_emit "OK"   "$__C_GREEN"  "$@"; }
warn() { __lab_emit "WARN" "$__C_YELLOW" "$@"; }
err()  { __lab_emit "ERR"  "$__C_RED"    "$@"; }
die()  { err "$@"; exit 1; }

section() {
  local line='----------------------------------------------------------------------'
  printf '%s%s%s\n%s%s== %s%s\n%s%s%s\n' "$__C_DIM" "$line" "$__C_RESET" \
    "$__C_BOLD" "$__C_BLUE" "$*" "$__C_RESET" "$__C_DIM" "$line" "$__C_RESET" >&2
  printf '%s\n== %s\n%s\n' "$line" "$*" "$line" >>"$LAB_RUN_LOG" 2>/dev/null || true
}

# need_cmd <binary> [hint]
need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Required binary not found: '$1'. ${2:-}"
}

# -----------------------------------------------------------------------------
# Disposable configuration copies, one per profile, under .runtime/.
# The attacks on the bare profile rewrite the files that are mounted: mounting
# config/ itself would corrupt the source, and the hardened profile would then
# start from an already poisoned configuration.
# -----------------------------------------------------------------------------

# __rm_runtime_dir <path>
# Step 03 freezes directories as 0555, which prevents even their owner from emptying
# them, and may give them to root: restore u+w first, then fall back on sudo.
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

# make_runtime_config <bare|hardened> — replaces the copy and prints its path.
make_runtime_config() {
  local src="$LAB_ROOT/config" dst="$RUNTIME_DIR/$1-config"
  [[ -d "$src" ]] || die "Configuration source not found: $src"
  __rm_runtime_dir "$dst"
  mkdir -p "$dst"
  cp -a "$src/." "$dst/"
  printf '%s' "$dst"
}

# ensure_runtime_config <bare|hardened> — prints the path of the copy, creating it
# only if step 03 has not run (single step started by hand).
ensure_runtime_config() {
  local dst="$RUNTIME_DIR/$1-config"
  if [[ -d "$dst" ]]; then printf '%s' "$dst"; else make_runtime_config "$1"; fi
}
