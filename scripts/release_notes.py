"""Release notes from the pull requests merged since the last release.

Reads the merge commit subjects on stdin, one a line, and prints Markdown.
A pull request's "## Release notes" section gives its lines; a bullet starting
"New:" or "Fixed:" goes under that heading and any other under "Changed".
Without the section the title is the line, unless it is housekeeping.
With --long it reads notes on stdin instead and prints the lines over the limit.
"""
import json
import re
import subprocess
import sys

SECTION = "## Release notes"
HEADINGS = ("New", "Fixed", "Changed")
HOUSEKEEPING = ("release", "chore", "ci", "docs", "test", "build")
# The most characters a line of the notes should run to.
LINE_LIMIT = 90

_NUMBER = re.compile(r"\(#(\d+)\)\s*$")
_TYPE = re.compile(r"^(\w+)(\([^)]*\))?:\s*")
_HEADING = re.compile(rf"^({'|'.join(HEADINGS)}):\s*", re.IGNORECASE)


def numbers(subjects):
    """Pull request numbers named at the end of merge commit subjects, oldest first."""
    found = [int(m.group(1)) for m in map(_NUMBER.search, subjects) if m]
    return list(reversed(found))


def section_bullets(body):
    """Bullets under the release notes heading, or None when the body has no such section."""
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


def title_bullet(title):
    """A title as one line, or None for housekeeping."""
    kind = _TYPE.match(title)
    if kind and kind.group(1).lower() in HOUSEKEEPING:
        return None
    text = _TYPE.sub("", title).strip()
    return text[:1].upper() + text[1:] if text else None


def notes(pulls):
    """Markdown for pull requests given as dicts with a title and a body."""
    grouped = {heading: [] for heading in HEADINGS}
    for pull in pulls:
        bullets = section_bullets(pull.get("body"))
        if bullets is None:
            line = title_bullet(pull.get("title", ""))
            bullets = [line] if line else []
        for bullet in bullets:
            match = _HEADING.match(bullet)
            heading = match.group(1).capitalize() if match else "Changed"
            text = _HEADING.sub("", bullet).strip()
            if text:
                grouped[heading].append(text[:1].upper() + text[1:])
    parts = []
    for heading in HEADINGS:
        if grouped[heading]:
            lines = "\n".join("- " + line for line in grouped[heading])
            parts.append(f"## {heading}\n{lines}")
    return "\n\n".join(parts)


def long_lines(markdown):
    """The bullets of some notes that run past the limit, without their dash."""
    bullets = [line[2:] for line in markdown.splitlines() if line.startswith("- ")]
    return [line for line in bullets if len(line) > LINE_LIMIT]


def fetch(number):
    out = subprocess.run(["gh", "pr", "view", str(number), "--json", "title,body"],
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
