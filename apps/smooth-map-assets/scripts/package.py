"""The zip of Smooth Map Assets to upload to CurseForge:

  python scripts/package.py <version>

Writes dist/SmoothMapAssets-<version>.zip with the SmoothMapAssets folder at its top, as WoW expects: the toc with the version in
it, the tables and the pictures; not the test pictures (NOT). A minute. It stops at a file that the toc lists and isn't there, a
table that doesn't compile (with luajit), an empty or unfinished picture, a kind of file that has no business in it, or a zip
that is too large. What is built stays on this PC (the pictures are made from the game's art), so CI can't do this."""
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
ADDON, DIST = ROOT / "SmoothMapAssets", ROOT / "dist"
NOT = {"Test", "Tga"}
MOST = 2_000_000_000                                    # bytes: as large as we take CurseForge to let a file be


def stop(why):
    sys.exit(f"ERROR: {why}")


def main():
    if len(sys.argv) != 2 or not re.fullmatch(r"\d+\.\d+\.\d+(-(alpha|beta)\d*)?", sys.argv[1]):
        stop("give a version, such as 1.0.0 or 1.0.0-beta1")
    version = sys.argv[1]
    toc = (ADDON / "SmoothMapAssets.toc").read_text("utf-8")
    if "@project-version@" not in toc:
        stop("the toc has no @project-version@")
    listed = [line.strip() for line in toc.splitlines() if line.strip() and not line.startswith("#")]
    files = [f for f in sorted(ADDON.rglob("*")) if f.is_file() and f.relative_to(ADDON).parts[0] not in NOT and f.suffix != ".toc"]
    names = {f.relative_to(ADDON).as_posix() for f in files}
    for name in listed:
        if name not in names:
            stop(f"{name} is in the toc but isn't built")
        if shutil.which("luajit") and subprocess.run(["luajit", "-e", f"assert(loadfile([[{ADDON / name}]]))"]).returncode:
            stop(f"{name} doesn't compile")
    for f in files:
        if f.suffix == ".blp":
            with open(f, "rb") as picture:
                if picture.read(4) != b"BLP2" or f.stat().st_size <= 1172:
                    stop(f"{f} is no whole picture: build it again")
        elif f.relative_to(ADDON).as_posix() not in listed:
            stop(f"{f} doesn't belong in a release")
    DIST.mkdir(exist_ok=True)
    out, new = DIST / f"SmoothMapAssets-{version}.zip", DIST / "new.zip"
    with zipfile.ZipFile(new, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        z.writestr("SmoothMapAssets/SmoothMapAssets.toc", toc.replace("@project-version@", version).replace("\r\n", "\n"))
        for f in files:
            z.write(f, "SmoothMapAssets/" + f.relative_to(ADDON).as_posix())
    size = new.stat().st_size
    if size > MOST:
        stop(f"the zip is {size / 1e6:.0f} MB")
    new.replace(out)
    print(f"{out}: {len(files) + 1} files, {sum(f.stat().st_size for f in files) / 1e6:.0f} MB, zipped {size / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
