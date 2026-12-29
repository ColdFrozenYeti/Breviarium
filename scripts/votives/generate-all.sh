#!/usr/bin/env bash
# Generates the reference pages for 2.1's votive offices (docs/2.1_votives_plan.md): the
# Dedication of a church (C8), the common of Our Lady (C11) and the 19 commons of the saints,
# every hour, for 1962, 1954 and the Dominican rite. The layout is Beta 4's
# (votives/<votive>/<Hour>/<year>.tar.gz, under op/ and da1954/ for the other two).
#
# Per rite:
#   - every office on the 2026 dates of dates.txt (Matins on a third of them), Vulgate +
#     English, priest off;
#   - the common of one martyr bishop (C2) on every day of 2026, the same way;
#   - every office on ten of those dates with the Pius XII psalter;
#   - every office on the 2044 dates of dates.txt, priest off and on (the
#     hold-out; Matins on half of them).
#
# It renders from a copy of the pinned DO with one correction, never from the submodule:
# DO means to give a votive common nine lessons (horascommon.pl:1829-1840), but a missing
# pair of brackets adds the rule "12" instead of "9 lectiones", so its Matins has three
# (docs/rubrics-votive-commons.md, section 3).
#
# Needs Perl with CGI.pm (apt-get update && apt-get install libcgi-pm-perl).
# Usage: scripts/votives/generate-all.sh [roman|da1954|op]   (default: all three)
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
gen="$here/../generate-fixture-set.sh"
rites="${1:-roman da1954 op}"
votives="C1 C1a C2 C2a C3 C3a C4 C4a C4c C5 C5a C5b C5c C6 C6a C6b C7 C7a C7b C8 C11"
hours="Matutinum Laudes Prima Tertia Sexta Nona Vespera Completorium"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -r "$here/../../data/divinum-officium/web" "$work/web"
perl -CSD -0777 -i -pe '
  my $n = s/"\\n" \. \$version =~ \/Monastic\/i \? (\x2712\x27) : (\x279\x27) \. (\x27 lectiones\x27)/"\\n" . (\$version =~ \/Monastic\/i ? $1 : $2) . $3/g;
  die "expected 2 places to correct, found " . ($n || 0) . "\n" unless $n == 2;
' "$work/web/cgi-bin/horas/horascommon.pl"
export DO_ROOT="$work"

grep '^2026' "$here/dates.txt" | awk 'NR % 6 == 3' > "$work/bea-dates.txt"
# Matins is by far the largest page and changes least with the date: a third of the dates.
{ grep '^2026' "$here/dates.txt" | awk 'NR % 3 == 1'; grep '^2044' "$here/dates.txt" | awk 'NR % 2 == 1'; } > "$work/matins-dates.txt"

for rite in $rites; do
  [ "$rite" = roman ] && r="" || r="$rite"
  for v in $votives; do
    for h in $hours; do
      [ "$h" = Matutinum ] && dates="$work/matins-dates.txt" || dates="$here/dates.txt"
      if [ "$v" = C2 ]; then
        "$gen" hours 2026 2026 "$h" "$v" "$r"
      else
        FIXTURE_DATES="$dates" "$gen" hours 2026 2026 "$h" "$v" "$r"
      fi
      FIXTURE_DATES="$work/bea-dates.txt" "$gen" hours-bea 2026 2026 "$h" "$v" "$r"
      FIXTURE_DATES="$dates" "$gen" hours-holdout 2044 2044 "$h" "$v" "$r"
    done
  done
done
echo "==> done"
