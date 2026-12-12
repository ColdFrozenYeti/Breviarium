# Draws docs/images/roadmap.svg, the README roadmap, in the app's night-mode palette.
# Build tooling only (nothing here ships in the app). Edit `rows` when a beta moves on,
# then run: python3 scripts/roadmap-svg.py

from xml.sax.saxutils import escape as e
W = 880
ROW = 66
TOP = 96
rows = [
    ("done", "Alpha–1.0", "Released", "Roman and Dominican offices, Matins to Compline · Office of the Dead · Ambrosian Compline"),
    ("done", "1.1", "Released", "Ambrosian Compline as prayed"),
    ("done", "1.2–1.3", "Released", "Eight colour themes · six typefaces · nine app icons"),
    ("done", "1.4", "Released", "Native on iPad: the open-book spread · the Kalendarium · visible menus"),
    ("done", "1.5", "Released", "Home Screen and Lock Screen widgets"),
    ("done", "1.6", "Released", "Reminders to pray the hours, scheduled on the device"),
    ("next", "1.7", "Next", "iPhone Duo · Thea · Keep screen awake · the first App Store release"),
    ("goal", "2.0", "Goal", "The 1954 office · votive offices · Ambrosian Office of the Dead, Little Office, full office"),
    ("later", "Maybe", "Later", "The Monastic office"),
]
H = TOP + ROW * len(rows) + 28
BG, WHITE, RUBRIC, ICON, CHROME, DIM = "#000000", "#FFFFFF", "#FF8080", "#FF4D33", "#B2B2B2", "#5C5C5C"
X = 64  # timeline x
serif = "'Hoefler Text', 'Iowan Old Style', Georgia, 'Times New Roman', serif"
sans = "-apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif"
out = []
a = out.append
a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" role="img" aria-labelledby="t d">')
a('<title id="t">Breviarium roadmap</title>')
a('<desc id="d">Released: the alpha to 1.0, the Roman office from Matins to Compline with the Little Office of Our Lady, the Office of the Dead, the Martyrology, the Dominican rite and Ambrosian Compline; 1.1, Ambrosian Compline as prayed; 1.2 and 1.3, colour themes, typefaces and app icons; 1.4, native iPad support with the open-book spread, the Kalendarium and visible menus; 1.5, widgets; 1.6, reminders. Next: 1.7, the iPhone Duo, the Thea icon and Keep screen awake, and the first App Store release. Then 2.0: the 1954 office (Divino Afflatu), votive offices, the Ambrosian Office of the Dead and Little Office, and the full Ambrosian office once a complete source is found. Maybe later: the Monastic office.</desc>')
a(f'<rect width="{W}" height="{H}" rx="18" fill="{BG}"/>')
a(f'<text x="{X-24}" y="52" font-family="{serif}" font-size="30" font-weight="700" fill="{WHITE}" letter-spacing="1.5">ROADMAP</text>')
a(f'<text x="{W-40}" y="52" text-anchor="end" font-family="{sans}" font-size="15" font-style="italic" fill="{RUBRIC}">Alpha to 2.0</text>')
a(f'<line x1="{X-24}" y1="68" x2="{X+59}" y2="68" stroke="{WHITE}" stroke-width="1"/>')
ys = [TOP + ROW * i + 22 for i in range(len(rows))]
# connecting line: solid through the released ones, dashed after
last_done = max(i for i, r in enumerate(rows) if r[0] == "done")
a(f'<line x1="{X}" y1="{ys[0]}" x2="{X}" y2="{ys[last_done+1]}" stroke="{ICON}" stroke-width="2"/>')
a(f'<line x1="{X}" y1="{ys[last_done+1]}" x2="{X}" y2="{ys[-2]}" stroke="{DIM}" stroke-width="2" stroke-dasharray="4 5"/>')
a(f'<line x1="{X}" y1="{ys[-2]}" x2="{X}" y2="{ys[-1]}" stroke="{DIM}" stroke-width="1.5" stroke-dasharray="1 5" stroke-linecap="round"/>')
for (kind, name, status, detail), y in zip(rows, ys):
    if kind == "done":
        a(f'<circle cx="{X}" cy="{y}" r="11" fill="{ICON}"/>')
        a(f'<path d="M{X-5} {y} l3.5 3.8 l6.5 -7.6" fill="none" stroke="{BG}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>')
        sc = CHROME
    elif kind == "next":
        a(f'<circle cx="{X}" cy="{y}" r="11" fill="{BG}" stroke="{ICON}" stroke-width="2.5"/>')
        a(f'<circle cx="{X}" cy="{y}" r="4.5" fill="{ICON}"/>')
        sc = ICON
    elif kind == "goal":
        a(f'<rect x="{X-10}" y="{y-10}" width="20" height="20" transform="rotate(45 {X} {y})" fill="{BG}" stroke="{WHITE}" stroke-width="2"/>')
        sc = WHITE
    elif kind == "wait":
        a(f'<circle cx="{X}" cy="{y}" r="10" fill="{BG}" stroke="{RUBRIC}" stroke-width="2" stroke-dasharray="3 3"/>')
        sc = RUBRIC
    elif kind == "later":
        a(f'<circle cx="{X}" cy="{y}" r="7" fill="{BG}" stroke="{DIM}" stroke-width="1.5" stroke-dasharray="2 3"/>')
        sc = CHROME
    else:
        a(f'<circle cx="{X}" cy="{y}" r="10" fill="{BG}" stroke="{CHROME}" stroke-width="2"/>')
        sc = CHROME
    name_fill = CHROME if kind in ("done", "later") else WHITE
    a(f'<text x="{X+32}" y="{y+2}" font-family="{serif}" font-size="21" font-weight="700" fill="{name_fill}">{e(name)}</text>')
    a(f'<text x="{W-40}" y="{y+1}" text-anchor="end" font-family="{sans}" font-size="12.5" font-weight="600" letter-spacing="1.2" fill="{sc}">{e(status.upper())}</text>')
    style = ' font-style="italic"' if kind == "later" else ""
    a(f'<text x="{X+32}" y="{y+25}" font-family="{sans}" font-size="15" fill="{CHROME}"{style}>{e(detail)}</text>')
a('</svg>')
open(__import__('os').path.join(__import__('os').path.dirname(__file__), '..', 'docs', 'images', 'roadmap.svg'), 'w').write("\n".join(out) + "\n")
