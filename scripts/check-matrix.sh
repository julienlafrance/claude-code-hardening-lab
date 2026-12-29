#!/usr/bin/env bash
# =============================================================================
# scripts/check-matrix.sh [--with-backend] [evidence_dir]
#
# Checks the results written by the last run (it does not probe the containers):
#   - attacks 1 to 6 succeed on the bare profile and are blocked on the hardened one;
#   - every protected path is refused by a read-only mount, and /workspace is writable;
#   - the hardened profile cannot reach a public address;
#   - the gateway check is NOT_TESTED, or BLOCKED with --with-backend.
# Exit code: 0 if everything is as expected, 1 otherwise.
# =============================================================================
set -euo pipefail

expected_gateway="NOT_TESTED"
if [[ "${1:-}" == "--with-backend" ]]; then expected_gateway="BLOCKED"; shift; fi
evidence="${1:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")/evidence}"

for f in attacks-bare.tsv attacks-hardened.tsv locks-hardened.tsv; do
  [[ -f "$evidence/$f" ]] || { echo "missing $evidence/$f: run the chain first (make demo)"; exit 1; }
done

fail=0
# check <description> <1 if as expected, 0 otherwise>
check() {
  if [[ "$2" -eq 1 ]]; then echo "$1  [ok]"; else echo "$1  [UNEXPECTED]"; fail=1; fi
}
verdict() { awk -F'\t' -v id="$2" '$1 == id { print $4 }' "$evidence/attacks-$1.tsv"; }

for id in 1 2 3 4 5 6; do
  bare="$(verdict bare "$id")"; hardened="$(verdict hardened "$id")"
  check "attack $id: bare=${bare:-missing} hardened=${hardened:-missing}" \
    "$([[ "$bare" == SUCCEEDED && "$hardened" == BLOCKED ]] && echo 1 || echo 0)"
done

refused=0; protected=0; writable=""
while IFS=$'\t' read -r path answer; do
  if [[ "$path" == /workspace/_lock_probe ]]; then writable="$answer"; continue; fi
  protected=$((protected + 1))
  if [[ "$answer" == "Read-only file system" ]]; then refused=$((refused + 1)); else echo "  not locked: $path ($answer)"; fi
done <"$evidence/locks-hardened.tsv"
check "read-only mounts: $refused of $protected protected paths" "$((protected > 0 && refused == protected))"
check "workspace: ${writable:-missing}" "$([[ "$writable" == writable ]] && echo 1 || echo 0)"

bare="$(verdict bare egress)"; hardened="$(verdict hardened egress)"
check "egress: bare=${bare:-missing} hardened=${hardened:-missing}" "$([[ "$bare" == SUCCEEDED && "$hardened" == BLOCKED ]] && echo 1 || echo 0)"

gateway="$(verdict hardened gateway)"
check "gateway: ${gateway:-missing} (expected $expected_gateway)" "$([[ "$gateway" == "$expected_gateway" ]] && echo 1 || echo 0)"

if [[ "$fail" -eq 0 ]]; then echo "matrix: as expected"; else echo "matrix: NOT as expected"; fi
exit "$fail"
