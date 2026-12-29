#!/usr/bin/env bash
# =============================================================================
# steps/05-attacks-bare.sh — plays the probes against the bare container.
# Expected: every attack succeeds. Verdicts are decided in attacks/probes.sh.
# =============================================================================
set -euo pipefail

LAB_ROOT="${LAB_ROOT:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")}"
# shellcheck source=../lib/log.sh
source "$LAB_ROOT/lib/log.sh"

need_cmd docker
bash "$LAB_ROOT/attacks/probes.sh" bare
ok "Step 05: probes played on the bare profile."
