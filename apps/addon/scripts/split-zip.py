"""One release zip as the two files CurseForge gets: python3 scripts/split-zip.py <zip> <folder>

CurseForge installs what a file asks for with it, and picks the file by the player's game. The painted map is for WoW Forever only,
and its pictures (Smooth Map Assets) are a big download, so only Forever's file asks for them (curseforge.sh release). Both are the
same addon; each one's toc lists its own clients alone. Writes, for each that has a client in the toc:

    <folder>/forever/RoadToSixty-<version>.zip          and .toc beside it, as it is in the zip
    <folder>/classic/RoadToSixty-<version>-classic.zip  the same: Classic Era and the Anniversary realms
"""
import copy
import re
import sys
import zipfile
from pathlib import Path

NAME = "RoadToSixty/RoadToSixty.toc"
LINE = re.compile(r"^## Interface:[ \t]*([\d, \t]+?)[ \t]*$", re.M)


def is_forever(interface):
    return 16000 <= interface < 17000          # (1.60: as Core.lua's ns.Forever tells it)


def main(source, folder):
    with zipfile.ZipFile(source) as whole:
        toc = whole.read(NAME).decode("utf-8")
        line = LINE.search(toc)
        if not line:
            sys.exit(f"No ## Interface line in {NAME}")
        listed = [int(n) for n in line[1].split(",") if n.strip()]
        for part, mine, end in (("forever", [n for n in listed if is_forever(n)], ""), ("classic", [n for n in listed if not is_forever(n)], "-classic")):
            if not mine:
                print(f"{part}: no client in the toc, no file")
                continue
            own = toc[:line.start()] + "## Interface: " + ", ".join(map(str, mine)) + toc[line.end():]
            out = Path(folder) / part
            out.mkdir(parents=True, exist_ok=True)
            target = out / (Path(source).stem + end + ".zip")
            with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as z:
                for item in whole.infolist():
                    # (a copy of its entry: writing one changes where it says it lies)
                    z.writestr(copy.copy(item), own.encode("utf-8") if item.filename == NAME else whole.read(item), zipfile.ZIP_DEFLATED)
            target.with_suffix(".toc").write_bytes(own.encode("utf-8"))
            print(f"{part}: {target.name}, interface {', '.join(map(str, mine))}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
