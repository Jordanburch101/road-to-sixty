"""The zip of Smooth Map to upload to CurseForge:

  python scripts/package.py <version>

Writes dist/SmoothMap-<version>.zip with the SmoothMap folder at its top, as WoW expects, and the same folder unpacked in build/. The
developer parts are left out: what stands between "#@debug@" and "#@end-debug@" in the toc and "--@debug@" and "--@end-debug@" in
Lua, and every Lua file the toc no longer lists. The version goes into the toc. It stops at a file that is listed and isn't there,
one that doesn't compile (with luajit), a marker left over or without its partner, or a kind of file that has no business in it.
The map's pictures are Smooth Map Assets' (apps/smooth-map-assets/scripts/package.py), another zip."""
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADDON, BUILD, DIST = ROOT / "SmoothMap", ROOT / "build" / "SmoothMap", ROOT / "dist"
NOTES = "WhatsNewData.lua"            # written here, never committed


def stop(why):
    sys.exit(f"ERROR: {why}")


def strip(text, mark, name):
    """The text without its developer blocks; mark is what a comment starts with."""
    kept, inside = [], False
    for line in text.splitlines():
        if line.strip() in (f"{mark}@debug@", f"{mark}@end-debug@"):
            if inside == (line.strip() == f"{mark}@debug@"):
                stop(f"{name} has a {line.strip()} without its partner")
            inside = not inside
        elif not inside:
            kept.append(line)
    if inside:
        stop(f"{name} has a {mark}@debug@ without its partner")
    return "\n".join(kept) + "\n"


def notes(version):
    """The window's notes (WhatsNew.lua), from CHANGELOG.md, by Road to Sixty's own script: a full release must have a section."""
    out = ROOT / "build" / NOTES
    out.parent.mkdir(exist_ok=True)
    if subprocess.run(["luajit", str(ROOT.parent / "addon/scripts/whatsnew-data.lua"), str(ROOT / "CHANGELOG.md"), str(out), version]).returncode:
        stop(f"{NOTES} could not be written from CHANGELOG.md")
    text = out.read_text("utf-8")
    out.unlink()
    return text


def main():
    if len(sys.argv) != 2 or not re.fullmatch(r"\d+\.\d+\.\d+(-(alpha|beta)\d*)?", sys.argv[1]):
        stop("give a version, such as 1.0.0 or 1.0.0-beta1")
    version = sys.argv[1]
    toc = strip((ADDON / "SmoothMap.toc").read_text("utf-8"), "#", "SmoothMap.toc")
    if "@project-version@" not in toc:
        stop("the toc has no @project-version@")
    build = {"SmoothMap.toc": toc.replace("@project-version@", version)}
    listed = [line.strip() for line in toc.splitlines() if line.strip() and not line.startswith("#")]
    for name in listed:
        if name == NOTES:
            build[name] = notes(version)
            continue
        if not (ADDON / name).is_file():
            stop(f"{name} is in the toc but isn't there")
        build[name] = strip((ADDON / name).read_text("utf-8"), "--", name)
    pictures = sorted(f.relative_to(ADDON).as_posix() for f in (ADDON / "Bar").glob("*.tga"))
    pictures += ["Fleet/wake.blp", "Bar/banner.blp"] + sorted(f.relative_to(ADDON).as_posix() for f in (ADDON / "Fog").glob("*.blp"))
    pictures += sorted(f.relative_to(ADDON).as_posix() for f in (ADDON / "Glow").glob("*.*") if f.suffix in (".tga", ".blp"))
    pictures.append("TownsfolkPlaces-LICENSE.txt")      # (not a picture, but it goes along as it is: that file's licence asks for it)
    for f in ADDON.rglob("*"):
        if f.is_file() and f.suffix not in (".lua", ".toc") and f.relative_to(ADDON).as_posix() not in pictures:
            stop(f"{f} doesn't belong in a release, or this script should know of it")
    for name, text in build.items():
        if re.search(r"@(end-)?debug@|@project-version@", text):
            stop(f"{name} has a marker left in it")
    shutil.rmtree(BUILD, ignore_errors=True)
    BUILD.mkdir(parents=True)
    for name, text in build.items():
        (BUILD / name).write_text(text, "utf-8", newline="\n")
        if name.endswith(".lua") and shutil.which("luajit") and subprocess.run(["luajit", "-e", f"assert(loadfile([[{BUILD / name}]]))"]).returncode:
            stop(f"{name} doesn't compile")
    for name in pictures:
        (BUILD / name).parent.mkdir(exist_ok=True)
        shutil.copyfile(ADDON / name, BUILD / name)
    DIST.mkdir(exist_ok=True)
    out = DIST / f"SmoothMap-{version}.zip"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name in [*build, *pictures]:
            z.write(BUILD / name, f"SmoothMap/{name}")
    left = sorted(f.name for f in ADDON.glob("*.lua") if f.name not in build)
    print(f"{out}: {len(build) + len(pictures)} files, {out.stat().st_size / 1e3:.0f} KB; left out: {', '.join(left) or 'nothing'}")


if __name__ == "__main__":
    main()
