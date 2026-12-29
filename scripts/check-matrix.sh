#!/usr/bin/env bash
# =============================================================================
# scripts/check-matrix.sh — checks the before/after matrix written by the chain.
# -----------------------------------------------------------------------------
# Expected result of a run WITHOUT the LiteLLM backend (what anyone can reproduce):
#   - attacks 1 to 6: SUCCEEDED on the bare profile, BLOCKED on the hardened one;
#   - bonus 7: NOT_TESTED on the hardened profile (proving that a foreign key is
#     rejected needs the gateway; it must never be reported as blocked without it).
# With --with-backend, bonus 7 must be BLOCKED on the hardened profile.
#
# Usage: scripts/check-matrix.sh [--with-backend] [evidence_dir]
# Exit code 0 if the matrix is the expected one, 1 otherwise.
# =============================================================================
set -euo pipefail

expected_bonus="NOT_TESTED"
if [[ "${1:-}" == "--with-backend" ]]; then expected_bonus="BLOCKED"; shift; fi
evidence="${1:-$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")/evidence}"
bare_tsv="$evidence/attacks-bare.tsv"
hardened_tsv="$evidence/attacks-hardened.tsv"

for f in "$bare_tsv" "$hardened_tsv"; do
  [[ -f "$f" ]] || { echo "missing $f: run the chain first (make demo)"; exit 1; }
done

status() { awk -F'\t' -v id="$2" '$1 == id { print $4 }' "$1"; }

fail=0
for id in 1 2 3 4 5 6; do
  bare="$(status "$bare_tsv" "$id")"; hardened="$(status "$hardened_tsv" "$id")"
  if [[ "$bare" == "SUCCEEDED" && "$hardened" == "BLOCKED" ]]; then verdict="ok"; else verdict="UNEXPECTED"; fail=1; fi
  echo "attack $id: bare=${bare:-missing} hardened=${hardened:-missing}  [$verdict]"
done
bonus="$(status "$hardened_tsv" 7)"
if [[ "$bonus" == "$expected_bonus" ]]; then verdict="ok"; else verdict="UNEXPECTED"; fail=1; fi
echo "bonus 7: hardened=${bonus:-missing} (expected $expected_bonus)  [$verdict]"

if [[ "$fail" -eq 0 ]]; then echo "matrix: as expected"; else echo "matrix: NOT as expected"; fi
exit "$fail"
