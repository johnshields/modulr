"""Release notes from the pull requests merged since the last release, for scripts/release.sh."""
import json
import re
import subprocess
import sys

SECTION = "## Release notes"
HEADINGS = ("New", "Fixed", "Changed")
HOUSEKEEPING = ("release", "chore", "ci", "docs", "test", "build")
TYPE_HEADINGS = {"fix": "Fixed", "feat": "New", "add": "New"}
LINE_LIMIT = 90

_NUMBER = re.compile(r"\(#(\d+)\)\s*$")
_TYPE = re.compile(r"^(\w+)(\([^)]*\))?:\s*")
_HEADING = re.compile(rf"^({'|'.join(HEADINGS)}):\s*", re.IGNORECASE)


def _capitalised(text):
    return text[:1].upper() + text[1:]


def numbers(subjects):
    found = [int(m.group(1)) for m in map(_NUMBER.search, subjects) if m]
    return list(reversed(found))


def section_bullets(body):
    lines = (body or "").replace("\r\n", "\n").split("\n")
    try:
        start = next(i for i, line in enumerate(lines) if line.strip().lower() == SECTION.lower())
    except StopIteration:
        return None
    bullets = []
    for line in lines[start + 1:]:
        if line.startswith("## "):
            break
        if line.lstrip().startswith(("- ", "* ")):
            bullets.append(line.lstrip()[2:].strip())
    return bullets


def title_bullet(title, branch=""):
    prefix = _TYPE.match(title)
    kind = (prefix.group(1) if prefix else branch.partition("/")[0]).lower()
    if kind in HOUSEKEEPING:
        return None
    text = _TYPE.sub("", title).strip()
    if not text:
        return None
    heading = TYPE_HEADINGS.get(kind)
    return f"{heading}: {text}" if heading else text


def notes(pulls):
    grouped = {heading: [] for heading in HEADINGS}
    for pull in pulls:
        bullets = section_bullets(pull.get("body"))
        if bullets is None:
            line = title_bullet(pull.get("title", ""), pull.get("headRefName") or "")
            bullets = [line] if line else []
        for bullet in bullets:
            match = _HEADING.match(bullet)
            heading = match.group(1).capitalize() if match else "Changed"
            text = _HEADING.sub("", bullet).strip()
            if text:
                grouped[heading].append(_capitalised(text))
    parts = []
    for heading in HEADINGS:
        if grouped[heading]:
            lines = "\n".join("- " + line for line in grouped[heading])
            parts.append(f"## {heading}\n{lines}")
    return "\n\n".join(parts)


def long_lines(markdown):
    bullets = [line[2:] for line in markdown.splitlines() if line.startswith("- ")]
    return [line for line in bullets if len(line) > LINE_LIMIT]


def fetch(number):
    out = subprocess.run(["gh", "pr", "view", str(number), "--json", "title,body,headRefName"],
                         check=True, capture_output=True, text=True).stdout
    return json.loads(out)


def main():
    if "--long" in sys.argv[1:]:
        for line in long_lines(sys.stdin.read()):
            print(line)
        return
    print(notes([fetch(n) for n in numbers(sys.stdin.read().splitlines())]))


if __name__ == "__main__":
    main()
