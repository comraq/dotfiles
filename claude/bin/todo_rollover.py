#!/usr/bin/env python3
import datetime
import re
import sys
from pathlib import Path

DAY_RE = re.compile(r"^## (\d{4}-\d{2}-\d{2})\s*$")
OPEN_RE = re.compile(r"^- \[ \] ")
KEEP_DAYS = 14


def split_sections(lines):
    header, sections, current = [], [], None
    for line in lines:
        m = DAY_RE.match(line)
        if m:
            current = {"date": datetime.date.fromisoformat(m.group(1)), "body": []}
            sections.append(current)
        elif current is None:
            header.append(line)
        else:
            current["body"].append(line)
    return header, sections


def take_open_items(body):
    carried, kept = [], []
    heading = None
    heading_emitted = False
    in_open_item = False
    for line in body:
        if line.startswith("### "):
            heading, heading_emitted, in_open_item = line, False, False
            kept.append(line)
            continue
        if OPEN_RE.match(line):
            if heading and not heading_emitted:
                if carried:
                    carried.append("")
                carried.append(heading)
                heading_emitted = True
            carried.append(line)
            in_open_item = True
            continue
        if in_open_item and line.startswith((" ", "\t")) and line.strip():
            carried.append(line)
            continue
        in_open_item = False
        kept.append(line)
    return carried, kept


def has_items(body):
    return any(l.startswith("- [") for l in body)


def main():
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / ".claude" / "todo.md"
    today = datetime.date.fromisoformat(sys.argv[2]) if len(sys.argv) > 2 else datetime.date.today()

    header, sections = split_sections(path.read_text().splitlines())
    if sections and sections[0]["date"] >= today:
        print(f"todo_rollover: {today} section already exists")
        return

    carried = []
    if sections:
        carried, sections[0]["body"] = take_open_items(sections[0]["body"])

    sections = [s for s in sections if has_items(s["body"])]
    sections = [s for s in sections if (today - s["date"]).days <= KEEP_DAYS]
    sections.insert(0, {"date": today, "body": [""] + carried + [""]})

    out = list(header)
    while out and not out[-1].strip():
        out.pop()
    for s in sections:
        body = s["body"]
        while body and not body[-1].strip():
            body.pop()
        out += ["", f"## {s['date'].isoformat()}"] + body
    path.write_text("\n".join(out) + "\n")
    print(f"todo_rollover: created {today}, carried {sum(1 for l in carried if OPEN_RE.match(l))} open items")


if __name__ == "__main__":
    main()
