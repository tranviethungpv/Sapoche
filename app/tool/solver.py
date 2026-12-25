#!/usr/bin/env python3
"""Packs yt-dlp's solver into app/assets/solver.js, which takes the locks off the addresses YouTube gives to televisions.

usage: app/tool/solver.py <folder of the yt_dlp_ejs package>

The solver (https://github.com/yt-dlp/ejs, Unlicense, with meriyah under ISC and astring under MIT: their notices stay at
the top of the file) takes YouTube's player apart, and now and then YouTube changes its player in a way the solver does not
know. A newer yt-dlp-ejs does then: `pip install -U yt-dlp-ejs`, run this again, and commit the file. Its first line names
the version; the phones make a player ready anew when that line changes (see `TvStreams`).
"""
import pathlib
import re
import sys

APP = pathlib.Path(__file__).resolve().parent.parent
PACKED = APP / "assets" / "solver.js"

# The scripts expect the modules of Node and a call that only browsers have. `solve` is what the phones call.
GLUE = """
function require(name) { const found = (lib.lib || lib)[name]; if (!found) throw new Error("no module " + name); return found; }
if (typeof structuredClone !== "function") { var structuredClone = (value) => JSON.parse(JSON.stringify(value)); }
"""
CALL = """
function solve(request) { return JSON.stringify(jsc.default(request)); }
"""


def packed(package):
    version = re.search(r"^(?:__version__ = )?version = '([\d.]+)'", (package / "_version.py").read_text("utf-8"), re.M)[1]
    scripts = package / "yt" / "solver"
    return (f"// yt-dlp-ejs {version}, packed by app/tool/solver.py\n"
            + (scripts / "lib.min.js").read_text("utf-8").rstrip() + "\n" + GLUE.strip() + "\n"
            + (scripts / "core.min.js").read_text("utf-8").rstrip() + "\n" + CALL.strip() + "\n")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    text = packed(pathlib.Path(sys.argv[1]))
    PACKED.write_text(text, "utf-8")
    print(f"{PACKED.relative_to(APP.parent)}: {text.splitlines()[0][3:]}, {len(text.encode())} bytes")
