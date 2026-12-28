"""Sends the zip of Smooth Map Assets to CurseForge, by way of GitHub: the zip can only be made on this PC, and only the repo's
workflow has CurseForge's token.

  python scripts/release.py <version> --check      all but the upload: is the way there open?
  python scripts/release.py <version> --upload     uploads it to CurseForge

First run scripts/package.py <version>. This puts dist/SmoothMapAssets-<version>.zip in the downloads bucket in parts (wrangler takes
no file over 300 MB), at a place named by the zip's own SHA-256, and starts the workflow "Smooth Map Assets release", which joins
them, checks that they are that zip, uploads it and deletes the parts. Parts that are there from a run before aren't sent again.
Needs `bunx wrangler login` and `gh auth login`, the version's section in CHANGELOG.md on main, and some minutes."""
import hashlib
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUCKET, PUBLIC = "road-to-sixty-downloads", "https://dl.roadtosixty.online"
WORKFLOW = "smooth-map-assets-release.yml"
PART = 250_000_000              # bytes


def stop(why):
    sys.exit(f"ERROR: {why}")


def run(*command, **more):
    # (through the shell on Windows, where bunx is a .cmd; nothing in these commands is from outside)
    return subprocess.run(command, shell=os.name == "nt", text=True, capture_output=True, encoding="utf-8", errors="replace", **more)


def there(key, size):
    """Whether the bucket has that part already, whole."""
    ask = urllib.request.Request(f"{PUBLIC}/{key}?{time.time():.0f}", method="HEAD", headers={"User-Agent": "release.py"})
    try:
        with urllib.request.urlopen(ask, timeout=30) as answer:
            return int(answer.headers.get("Content-Length") or -1) == size
    except (urllib.error.URLError, TimeoutError):
        return False


def main():
    if len(sys.argv) != 3 or not re.fullmatch(r"\d+\.\d+\.\d+(-(alpha|beta)\d*)?", sys.argv[1]) or sys.argv[2] not in ("--check", "--upload"):
        stop("give a version and --check or --upload, such as: 1.1.0 --check")
    version, upload = sys.argv[1], sys.argv[2] == "--upload"
    file = ROOT / "dist" / f"SmoothMapAssets-{version}.zip"
    if not file.exists():
        stop(f"there is no {file.name} in dist: run scripts/package.py {version}")
    with zipfile.ZipFile(file) as z:
        if f"## Version: {version}\n" not in z.read("SmoothMapAssets/SmoothMapAssets.toc").decode():
            stop("the zip's toc has another version")
    if not re.search(rf"^## {re.escape(version)}\s*$", (ROOT / "CHANGELOG.md").read_text("utf-8"), re.M):
        stop(f"CHANGELOG.md has no section for {version}")
    size, sha = file.stat().st_size, hashlib.sha256()
    with open(file, "rb") as f:
        while piece := f.read(1 << 22):
            sha.update(piece)
    sha, parts = sha.hexdigest(), -(-size // PART)
    print(f"{file.name}: {size / 1e6:.0f} MB in {parts} parts, {sha}", flush=True)
    # A token for the DNS goes before wrangler's own sign-in, and can't write to the bucket.
    env = {k: v for k, v in os.environ.items() if k != "CLOUDFLARE_API_TOKEN"}
    with tempfile.TemporaryDirectory() as folder, open(file, "rb") as f:
        for n in range(parts):
            key, part = f"staging/{sha}/{n}", Path(folder) / str(n)
            data = f.read(PART)
            if there(key, len(data)):
                print(f"  part {n + 1} is there already", flush=True)
                continue
            part.write_bytes(data)
            for tries in range(3):
                put = run("bunx", "wrangler", "r2", "object", "put", f"{BUCKET}/{key}", "--file", str(part), "--remote", "--content-type", "application/octet-stream", "--cache-control", "no-store", env=env)
                if put.returncode == 0:
                    break
                time.sleep(10)
            else:
                stop(f"part {n + 1} could not be sent: {(put.stdout + put.stderr)[-400:]}")
            part.unlink()
            print(f"  part {n + 1} sent", flush=True)
    start = run("gh", "workflow", "run", WORKFLOW, "--ref", "main", "-f", f"version={version}", "-f", f"sha256={sha}", "-f", f"parts={parts}", "-f", f"upload={str(upload).lower()}", cwd=ROOT)
    if start.returncode:
        stop(f"the workflow could not be started: {start.stderr.strip()}")
    time.sleep(6)
    last = run("gh", "run", "list", "--workflow", WORKFLOW, "--limit", "1", "--json", "url", "--jq", ".[0].url", cwd=ROOT)
    print(f"{'Uploading' if upload else 'Only checking'}: {last.stdout.strip()}")


if __name__ == "__main__":
    main()
