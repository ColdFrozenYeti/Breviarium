#!/usr/bin/env bash
# Generates one of Beta 1's oracle fixture sets (docs/Beta_1_plan.md, "Oracle fixtures"):
# every date of the given years, rendered by the pinned Divinum Officium checkout on the
# host (Perl with CGI.pm, e.g. Debian/Ubuntu's libcgi-pm-perl), one archive per year.
#
#   vulgate    Vulgate Latin only, priest off, "flat" pages -> vulgate/<year>.tar.gz
#   bilingual  Vulgate Latin + English, priest off, "rows"  -> bilingual/<year>.tar.gz
#   holdout    Vulgate Latin + English, priest off and on, "rows"
#                                                          -> holdout/<year>-bilingual.tar.gz
#
# Beta 2's day hours take the hour as a fourth argument (DO's name: Laudes, Prima, Tertia,
# Sexta, Nona, Completorium):
#   hours          Vulgate Latin + English, priest off, "rows" -> hours/<hour>/<year>.tar.gz
#   hours-bea      Pius XII Latin only, priest off, "flat"     -> hours-bea/<hour>/<year>.tar.gz
#   hours-holdout  Vulgate Latin + English, priest off and on  -> holdout/<year>-<hour>.tar.gz
#
# "flat" and "rows" are scripts/docker/oracle-worker.sh's output formats. Host renders
# were checked byte-identical to the container's (docs/PLAN.md, B1-M2), and the alpha's
# Bea sets are made by generate-oracle-fixtures.sh and generate-holdout-fixtures.sh.
#
# Usage: scripts/generate-fixture-set.sh vulgate 2025 2040
#        scripts/generate-fixture-set.sh holdout 2044 2044
#        scripts/generate-fixture-set.sh hours 2025 2040 Laudes
set -euo pipefail

set_name="${1:?usage: $0 vulgate|bilingual|holdout|hours|hours-bea|hours-holdout <first-year> <last-year> [hour] [votive] [rite]}"
first="${2:?first year}"
last="${3:?last year}"
hour="${4:-Vespera}"
# Beta 4: DO's votive office, C12 (the Little Office of Our Lady) or C9 (the Office of the
# Dead). The hours and hours-bea sets then go to votives/<votive>/<hour> and
# votives-bea/<votive>/<hour>, and the hold-out to holdout/<year>-<votive>-<hour>.
votive="${5:-}"
# Beta 5: the rite. Empty for the Roman office; "op" for DO's "Ordo Praedicatorum - 1962",
# whose sets go under op/ with the same layout (op/hours/<Hour>, op/holdout, ...).
# 2.0 Beta 1: "da1954" for DO's "Divino Afflatu - 1954", under da1954/.
rite="${6:-}"
case "$rite" in
  "")  do_version="Rubrics 1960" ; prefix="" ;;
  op)  do_version="Ordo Praedicatorum - 1962" ; prefix="op/" ;;
  # 2.0 Beta 1: the 1954 office, DO's "Divino Afflatu - 1954" (docs/2.0_Beta_1_plan.md),
  # under da1954/ with the same layout.
  da1954) do_version="Divino Afflatu - 1954" ; prefix="da1954/" ;;
  *) echo "unknown rite: $rite" >&2; exit 2 ;;
esac
# 2.1: FIXTURE_DATES=<file of YYYY-MM-DD lines> renders only those dates of the given years
# (the votive offices of 2.1), and DO_ROOT=<dir with web/> renders from another copy of DO
# (scripts/votives/generate-all.sh's corrected one).
fixture_dates="${FIXTURE_DATES:+$(realpath "$FIXTURE_DATES")}"
lang1=Latin
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

case "$set_name" in
  vulgate)   lang2=Latin;   format=flat; suffix=latin.txt;     priests="0"; dest=vulgate ;;
  bilingual) lang2=English; format=rows; suffix=bilingual.tsv; priests="0"; dest=bilingual ;;
  holdout)   lang2=English; format=rows; suffix=bilingual.tsv; priests="0 1"; dest=holdout ;;
  hours)     lang2=English; format=rows; suffix=bilingual.tsv; priests="0"; dest="hours/$hour" ;;
  hours-bea) lang1=Latin-Bea; lang2=Latin-Bea; format=flat; suffix=latin.txt; priests="0"; dest="hours-bea/$hour" ;;
  hours-holdout) lang2=English; format=rows; suffix=bilingual.tsv; priests="0 1"; dest=holdout ;;
  *) echo "unknown set: $set_name" >&2; exit 2 ;;
esac
if [ -n "$votive" ]; then
  case "$set_name" in
    hours)     dest="votives/$votive/$hour" ;;
    hours-bea) dest="votives-bea/$votive/$hour" ;;
    hours-holdout) ;;
    *) echo "votive only with hours, hours-bea or hours-holdout" >&2; exit 1 ;;
  esac
fi

dest="$prefix$dest"
raw_dir="data/oracle-fixtures/raw-${rite:+$rite-}$set_name-$hour${votive:+-$votive}"
rm -rf "$raw_dir"
mkdir -p "$raw_dir" "data/oracle-fixtures/$dest"

ONLY_DATES="$fixture_dates" perl -e '
  my ($first, $last, $lang1, $lang2, $format, $suffix, $hour, $votive, @priests) = @ARGV;
  my %only;
  if ($ENV{ONLY_DATES}) {
    open(my $f, "<", $ENV{ONLY_DATES}) or die "dates: $!";
    while (<$f>) { $only{$1} = 1 if /^(\d{4}-\d\d-\d\d)/ }
    die "no dates in $ENV{ONLY_DATES}\n" unless %only;
  }
  for my $y ($first .. $last) {
    my $leap = ($y % 4 == 0 && $y % 100 != 0) || $y % 400 == 0;
    my @dim = (31, $leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31);
    for my $m (1 .. 12) {
      for my $d (1 .. $dim[$m - 1]) {
        my $iso = sprintf("%04d-%02d-%02d", $y, $m, $d);
        next if %only && !$only{$iso};
        for my $p (@priests) {
          my $tag = $p ? "priestY" : "priestN";
          print "$m-$d-$y\t$p\t$lang2\t$y/${iso}_${tag}_$suffix\t$lang1\t$format\t$hour\t$votive\n";
        }
      }
    }
  }
' "$first" "$last" "$lang1" "$lang2" "$format" "$suffix" "$hour" "$votive" $priests > "$raw_dir/manifest.tsv"
echo "==> $(wc -l < "$raw_dir/manifest.tsv") renders ($set_name, $first-$last)"

DO_ROOT="${DO_ROOT:-$repo_root/data/divinum-officium}" ORACLE_RAW="$raw_dir" ORACLE_VERSION="$do_version" \
  xargs -d '\n' -P "$(nproc)" -I{} bash scripts/docker/oracle-worker.sh "{}" < "$raw_dir/manifest.tsv"

empty_count=$(find "$raw_dir" -mindepth 2 -type f -empty | wc -l | tr -d ' ')
if [ "$empty_count" -gt 0 ]; then
  echo "ERROR: $empty_count empty renders" >&2
  exit 1
fi

for year in $(seq "$first" "$last"); do
  name="$year"
  [ "$set_name" = holdout ] && name="$year-bilingual"
  [ "$set_name" = hours-holdout ] && name="$year-${votive:+$votive-}$hour"
  # Sorted names and a fixed mtime keep the archives byte-identical across runs.
  tar -C "$raw_dir" --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf - "$year" \
    | gzip -n > "data/oracle-fixtures/$dest/$name.tar.gz"
  echo "    $dest/$name.tar.gz ($(du -h "data/oracle-fixtures/$dest/$name.tar.gz" | cut -f1))"
done
rm -rf "$raw_dir"
