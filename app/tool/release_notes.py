#!/usr/bin/env python3
"""Packs app/release-notes/ into app/assets/release-notes.json, the one file the app reads the notes from.

usage: app/tool/release_notes.py [--check]

Run it after writing the notes of a version, and commit both. In an APK or an IPA the hundreds of small files took more
room by their names than by their words. The newest version is the first line, so that a release adds one line.
--check changes nothing: it ends with 1 when the packed file is not what the folder says.
"""
import json
import pathlib
import re
import sys

APP = pathlib.Path(__file__).resolve().parent.parent
FOLDER, PACKED = APP / "release-notes", APP / "assets" / "release-notes.json"


def packed():
    names = [p.name[: -len(".txt")] for p in FOLDER.glob("*.txt") if re.fullmatch(r"\d+(\.\d+)*\.txt", p.name)]
    lines = []
    for name in sorted(names, key=lambda v: [int(part) for part in v.split(".")], reverse=True):
        notes = {"en": (FOLDER / f"{name}.txt").read_text("utf-8")}
        vietnamese = FOLDER / f"{name}.vi.txt"
        if vietnamese.exists():
            notes["vi"] = vietnamese.read_text("utf-8")
        lines.append(f"{json.dumps(name)}: {json.dumps(notes, ensure_ascii=False)}")
    return "{\n" + ",\n".join(lines) + "\n}\n"


if __name__ == "__main__":
    text = packed()
    if "--check" not in sys.argv[1:]:
        PACKED.write_text(text, "utf-8")
        print(f"{PACKED.relative_to(APP.parent)}: {len(text.splitlines()) - 2} versions, {len(text.encode())} bytes")
    elif not PACKED.exists() or PACKED.read_text("utf-8") != text:
        sys.exit(f"{PACKED.relative_to(APP.parent)} is not what app/release-notes says: run app/tool/release_notes.py and commit")
