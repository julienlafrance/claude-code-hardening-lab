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

# "hardened" alone is for scripts/recreate-daily.sh: replacing the bare copy while its
# container runs would break the mounts, which point to the old files.
PROFILES="${1:-both}"
[[ "$PROFILES" == "both" || "$PROFILES" == "hardened" ]] || die "Usage: steps/03-config-perms.sh [both|hardened]"

if [[ "$PROFILES" == "both" ]]; then
  info "Bare copy: $(make_runtime_config bare)"
fi
COPY="$(make_runtime_config hardened)"

LOCKED=(project-settings.json project-CLAUDE.md project-mcp.json project-skills user-settings.json user-skills)
for name in "${LOCKED[@]}"; do
  [[ -e "$COPY/$name" ]] || die "Missing from config/: $name"
  find "$COPY/$name" -type d -exec chmod 0555 {} +
  find "$COPY/$name" -type f -exec chmod 0444 {} +
done

as_root=()
owner="root:root"
if [[ "$(id -u)" -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1; then
    as_root=(sudo)
  else
    owner="$(id -un)"
    warn "Neither root nor non-interactive sudo: the hardened copy stays owned by $owner. The 0444/0555 modes and the read-only mounts still apply."
  fi
fi
if [[ "$owner" == "root:root" ]]; then
  ${as_root[@]+"${as_root[@]}"} chown -R root:root "${LOCKED[@]/#/$COPY/}"
fi

ok "Hardened copy: $COPY (files 0444, directories 0555, owner $owner)."
