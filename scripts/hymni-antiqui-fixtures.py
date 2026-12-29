#!/usr/bin/env python3
"""Oracle fixtures for *Hymni antiqui* (2.1): the hymn of every hour as Divinum Officium
gives it with "Use antique hymns" on (`oldhymns=1`), Latin and English.

Only the hymn changes with that option (docs/hymni-antiqui.md, section 2), so only the hymn
is kept; the ordinary fixtures cover the rest of the page. Each edition and hour gives one
file, data/oracle-fixtures/hymni-antiqui/<edition>/<hour>.json.gz:
  {"texts": [[latin, english], ...], "days": {"2025-01-01": index, ...}}
index -1 means the hour has no hymn. Text is cleaned as in oracle-worker.sh's rows.

The votive Communes (docs/rubrics-votive-commons.md) go together in <edition>-votives, on the
2026 dates of scripts/votives/dates.txt, with "C2 2026-01-01" for the date.

Usage: hymni-antiqui-fixtures.py <1962|1954> <Hour> [first-year] [last-year] [C12]
       hymni-antiqui-fixtures.py <1962|1954> <Hour> votives
Needs only Perl with CGI.pm, like scripts/generate-fixture-set.sh.
"""
import datetime, gzip, html, json, os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VOTIVES = "C2 C2a C3 C3a C4 C4a C4c C5 C5a C5b C5c C6 C6a C6b C7 C7a C7b C8 C11".split()
VERSIONS = {"1962": "Rubrics 1960 - 1960", "1954": "Divino Afflatu - 1954"}


def clean(cell):
    text = html.unescape(re.sub(r"<[^>]+>", "", cell))
    return re.sub(r"\s+", " ", text).strip()


def trimmed(cell):
    """The hymn alone: without its heading, the chapter before it and the versicle after it
    (the day hours print all three in one row), or None where DO omits the hymn."""
    if re.search(r"^\S*( Next)? ?\S* ?Hymn(us)?\{(omittitur|omit)\}", cell):
        return None
    after_chapter = re.search(r"℟\. [^.]*\. Hymn(?:us)?\b", cell)
    start = after_chapter or re.search(r"\bHymn(?:us)?\b", cell)
    text = re.sub(r"\{[^}]*\}", "", cell[start.end():])
    text = re.sub(r"\s+", " ", text.split("℣.")[0]).strip()
    # Holy Thursday's Vespers: "Capitulum Hymnus Versus{omittitur}".
    return None if text in ("Versus", "Verse") else text


def hymn(page):
    for row in re.split(r"<TR>", page, flags=re.I)[1:]:
        cells = [clean(c) for c in re.split(r"<TD[^>]*>", row, flags=re.I)[1:]]
        if len(cells) == 2 and re.search(r"(^|Next )(Capitulum )?Hymnus\b", cells[0]):
            texts = [trimmed(c) for c in cells]
            return texts if texts[0] else None
    return None


def render(job):
    edition, hour, date, votive = job
    args = ["perl", ROOT + "/data/divinum-officium/web/cgi-bin/horas/officium.pl", "version=" + VERSIONS[edition],
            "command=pray" + hour, f"date={date.month}-{date.day}-{date.year}", "lang1=Latin", "lang2=English", "content=1", "oldhymns=1"]
    if votive:
        args.append("votive=" + votive)
    page = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.decode("utf-8")
    if len(page) < 2000:
        sys.exit(f"empty render: {job}")
    return date.isoformat(), hymn(page)


def main():
    edition, hour = sys.argv[1:3]
    if sys.argv[3:] == ["votives"]:
        votive = "votives"
        with open(f"{ROOT}/scripts/votives/dates.txt") as lines:
            dates = [datetime.date.fromisoformat(line[:10]) for line in lines if line.startswith("2026")]
        jobs = [(edition, hour, date, code) for code in VOTIVES for date in dates]
    else:
        first, last = (int(y) for y in (sys.argv[3:5] or (2025, 2040)))
        votive = sys.argv[5] if len(sys.argv) > 5 else ""
        day, jobs = datetime.date(first, 1, 1), []
        while day.year <= last:
            jobs.append((edition, hour, day, votive))
            day += datetime.timedelta(1)
    texts, index, days = [], {}, {}
    with ThreadPoolExecutor(int(os.environ.get("JOBS", os.cpu_count()))) as pool:
        for job, (date, found) in zip(jobs, pool.map(render, jobs)):
            if votive == "votives":
                date = f"{job[3]} {date}"
            if found is None:
                days[date] = -1
                continue
            key = tuple(found)
            if key not in index:
                index[key] = len(texts)
                texts.append(found)
            days[date] = index[key]
    folder = f"{ROOT}/data/oracle-fixtures/hymni-antiqui/{edition}{'-' + votive if votive else ''}"
    os.makedirs(folder, exist_ok=True)
    data = json.dumps({"texts": texts, "days": days}, ensure_ascii=False, sort_keys=True).encode()
    with open(f"{folder}/{hour}.json.gz", "wb") as out:
        out.write(gzip.compress(data, mtime=0))
    print(edition, votive, hour, len(days), "days,", len(texts), "texts,", sum(1 for i in days.values() if i < 0), "without a hymn")


main()
