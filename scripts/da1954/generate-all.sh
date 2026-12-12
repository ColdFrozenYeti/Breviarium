#!/usr/bin/env bash
# Generates every 2.0 Beta 1 fixture set for "Divino Afflatu - 1954" under
# data/oracle-fixtures/da1954/, in the layout of the Dominican sets (op/, data/SOURCE.md):
# every hour 2025-2040 (Vulgate + English, and Pius XII), the 2044 hold-outs (priest off
# and on), the Little Office (2026-2027) and the Office of the Dead (2026).
# Needs Perl with CGI.pm. Run from anywhere: scripts/da1954/generate-all.sh
set -euo pipefail
gen="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/generate-fixture-set.sh"
hours="Matutinum Laudes Prima Tertia Sexta Nona Vespera Completorium"
for h in $hours; do
  "$gen" hours 2025 2040 "$h" "" da1954
  "$gen" hours-bea 2025 2040 "$h" "" da1954
  "$gen" hours-holdout 2044 2044 "$h" "" da1954
done
for h in $hours; do
  "$gen" hours 2026 2027 "$h" C12 da1954
  "$gen" hours-bea 2026 2027 "$h" C12 da1954
  "$gen" hours-holdout 2044 2044 "$h" C12 da1954
done
for h in Matutinum Laudes Vespera; do
  "$gen" hours 2026 2026 "$h" C9 da1954
  "$gen" hours-bea 2026 2026 "$h" C9 da1954
  "$gen" hours-holdout 2044 2044 "$h" C9 da1954
done
echo "==> done"
