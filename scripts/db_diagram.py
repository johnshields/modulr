"""db_diagram

Draws the library database diagram from the Swift schema files.
"""

import json
import re
import sqlite3
import sys
from html import escape
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCHEMAS = ROOT / "Modulr" / "Data"
DIAGRAM = SCHEMAS / "database.svg"
ICONS = Path(__file__).with_name("db_diagram_icons.json")

BOX_WIDTH, ROW, HEAD, PAD, MARGIN = 262, 19, 32, 8, 96
COLUMNS, GAP_X, GAP_Y, TOP = 4, 60, 64, 70
ICON = 18

TABLES = [
    "playlist_folders", "playlist_folder_items", "playlists", "playlist_tracks",
    "cues", "grids", "favorites", "sockseek_downloads",
    "settings", "recents",
]
LINKS = [
    ("playlist_folders", "uid", "1", "playlist_folder_items", "folder_uid", "0..*"),
    ("playlist_folder_items", "playlist_uid", "0..1", "playlists", "uid", "1"),
    ("playlists", "uid", "1", "playlist_tracks", "playlist_uid", "0..*"),
]
PARENT = ("playlist_folders", "parent_uid", "uid")
MARKS = {
    "key": "M1 7a2.2 2.2 0 1 0 4.4 0A2.2 2.2 0 0 0 1 7M5.4 7H13M10.5 7v2.6M12.6 7v2",
    "unique": "M7 2l5 5-5 5-5-5z",
    "pair": "M4.5 3.5 8 7l-3.5 3.5L1 7zM9.5 3.5 13 7l-3.5 3.5",
    "optional": "M7 3a4 4 0 1 0 0 8 4 4 0 0 0 0-8",
}
LEGEND = [("key", "primary key"), ("unique", "unique"), ("pair", "unique together"), ("optional", "may be empty")]
NOTES = [
    "Lines join rows by uid. SQLite declares no foreign keys; the app keeps them in step.",
    "There is no tracks table. A track is its audio file, named by path in cues, grids,",
    "playlist_tracks (track_url), favorites and sockseek_downloads. recents holds folder paths.",
    "path_key is the path normalised and lower-cased, so a file matches whatever its letter case.",
    "favorites.kind is folder, playlist or track. A playlist favorite stores playlists.uid in path.",
    "A row with deleted_at set is treated as removed.",
]
STYLE = """
text { font-family: -apple-system, "Helvetica Neue", Helvetica, Arial, sans-serif; font-size: 12px; fill: #f5f5f7; }
.bg { fill: #111113; }
.box { fill: #1d1d1f; stroke: #3a3a3c; stroke-width: 1; }
.head { fill: #2a2a2d; }
.title { font-size: 14px; font-weight: 600; }
.heading { font-size: 18px; font-weight: 600; }
.pk { font-weight: 600; }
.dim { fill: #98989d; font-size: 11px; }
.line { fill: none; stroke: #98989d; stroke-width: 1.2; }
.mark { fill: none; stroke: #98989d; stroke-width: 1.2; stroke-linecap: round; stroke-linejoin: round; }
"""


def database():
    db = sqlite3.connect(":memory:")
    creates, upgrades = [], []
    for path in sorted(SCHEMAS.glob("*Schema.swift")):
        source = path.read_text()
        creates += re.findall(r'"""\n(.*?)"""', source, re.DOTALL)
        upgrades += re.findall(r'"(ALTER TABLE [^"]+)"', source)
    for script in creates:
        db.executescript(script)
    for statement in upgrades:
        try:
            db.execute(statement)
        except sqlite3.OperationalError:
            pass
    return db


def columns(db, table):
    single, paired = set(), set()
    for index in db.execute(f"SELECT name FROM pragma_index_list('{table}') WHERE \"unique\" = 1").fetchall():
        members = [row[0] for row in db.execute(f"SELECT name FROM pragma_index_info('{index[0]}')")]
        (single if len(members) == 1 else paired).update(members)
    rows = []
    for name, kind, required, key in db.execute(f"SELECT name, type, \"notnull\", pk FROM pragma_table_info('{table}')"):
        marks = ["key"] if key else []
        marks += ["unique"] if name in single else []
        marks += ["pair"] if name in paired else []
        marks += ["optional"] if not required and not key else []
        rows.append((name, kind, marks))
    return rows


def mark(name, x, y):
    return f'<path d="{MARKS[name]}" transform="translate({x} {y})" class="mark"/>'


def render():
    db = database()
    found = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")}
    if found != set(TABLES):
        sys.exit(f"Update TABLES in scripts/db_diagram.py: {sorted(found ^ set(TABLES))}")
    schema = {table: columns(db, table) for table in TABLES}
    icons = json.loads(ICONS.read_text())
    out, boxes, y, tallest = [], {}, TOP, 0
    for position, table in enumerate(TABLES):
        column = position % COLUMNS
        if column == 0 and position:
            y += tallest + GAP_Y
            tallest = 0
        x = MARGIN + column * (BOX_WIDTH + GAP_X)
        height = HEAD + len(schema[table]) * ROW + PAD
        tallest = max(tallest, height)
        boxes[table] = (x, y, height)
        out.append(f'<rect x="{x}" y="{y}" width="{BOX_WIDTH}" height="{height}" rx="6" class="box"/>')
        out.append(f'<path d="M{x + 1} {y + HEAD}V{y + 7}a6 6 0 0 1 6-6h{BOX_WIDTH - 14}a6 6 0 0 1 6 6V{y + HEAD}z" class="head"/>')
        png = icons[table]["png"]
        out.append(f'<image x="{x + 10}" y="{y + 7}" width="{ICON}" height="{ICON}" href="data:image/png;base64,{png}"/>')
        out.append(f'<text x="{x + 35}" y="{y + 21}" class="title">{table}</text>')
        for index, (name, kind, marks) in enumerate(schema[table]):
            line = y + HEAD + 16 + index * ROW
            css = ' class="pk"' if "key" in marks else ""
            out.append(f'<text x="{x + 10}" y="{line}"{css}>{name}: {kind}</text>')
            for offset, name in enumerate(reversed(marks)):
                out.append(mark(name, x + BOX_WIDTH - 24 - offset * 18, line - 11))

    def anchor(table, column):
        names = [row[0] for row in schema[table]]
        return boxes[table][1] + HEAD + 11 + names.index(column) * ROW

    for left, left_column, left_count, right, right_column, right_count in LINKS:
        start, end = boxes[left][0] + BOX_WIDTH, boxes[right][0]
        from_y, to_y = anchor(left, left_column), anchor(right, right_column)
        out.append(f'<path d="M{start} {from_y}H{(start + end) // 2}V{to_y}H{end}" class="line"/>')
        out.append(f'<text x="{start + 6}" y="{from_y - 5}" class="dim">{left_count}</text>')
        out.append(f'<text x="{end - 6}" y="{to_y - 5}" class="dim" text-anchor="end">{right_count}</text>')
    table, child, parent = PARENT
    x, child_y, parent_y = boxes[table][0], anchor(table, child), anchor(table, parent)
    out.append(f'<path d="M{x} {child_y}H{x - 22}V{parent_y}H{x}" class="line"/>')
    out.append(f'<text x="{x - 26}" y="{parent_y - 5}" class="dim" text-anchor="end">0..1</text>')
    out.append(f'<text x="{x - 26}" y="{(child_y + parent_y) // 2 + 4}" class="dim" text-anchor="end">parent</text>')
    out.append(f'<text x="{x - 26}" y="{child_y + 14}" class="dim" text-anchor="end">0..*</text>')

    note_x, note_y = MARGIN + 2 * (BOX_WIDTH + GAP_X), y
    note_width, note_height = 2 * BOX_WIDTH + GAP_X, 58 + len(NOTES) * ROW
    out.append(f'<rect x="{note_x}" y="{note_y}" width="{note_width}" height="{note_height}" rx="6" class="box"/>')
    out.append(f'<text x="{note_x + 12}" y="{note_y + 22}" class="title">Notes</text>')
    for index, (name, label) in enumerate(LEGEND):
        out.append(mark(name, note_x + 12 + index * 138, note_y + 32))
        out.append(f'<text x="{note_x + 32 + index * 138}" y="{note_y + 43}" class="dim">{label}</text>')
    for index, note in enumerate(NOTES):
        out.append(f'<text x="{note_x + 12}" y="{note_y + 66 + index * ROW}">{escape(note)}</text>')

    width = 2 * MARGIN - 40 + COLUMNS * BOX_WIDTH + (COLUMNS - 1) * GAP_X
    height = max(y + tallest, note_y + note_height) + 40
    body = "\n".join(out)
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}" role="img" aria-labelledby="t">
<title id="t">UML class diagram of the Modulr library database: its tables, columns and links</title>
<style>{STYLE}</style>
<rect class="bg" width="{width}" height="{height}"/>
<text x="{MARGIN}" y="40" class="heading">Modulr database (modulr.sqlite)</text>
{body}
</svg>
"""


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        sys.exit(0 if DIAGRAM.exists() and DIAGRAM.read_text() == render() else f"Run just db-diagram: {DIAGRAM.name} is out of date.")
    DIAGRAM.write_text(render())
