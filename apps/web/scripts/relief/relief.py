"""The relief map's one command: what is drawn, what is waiting, and a runner that works through it.

    python relief.py status                       what runs, what waits, what is on the map, what is out of date
    python relief.py add block 15,22 [59,30 ...]  draw blocks again (their old picture stays on the map until then)
    python relief.py add note 60                  the blocks a note's paint lies on
    python relief.py add city blackrock [--try]   a cut-away; --try only into the work folder, to look at
    python relief.py add join [15,22 ...]         lay blocks already drawn again (all of them: half an hour)
    python relief.py add water | add pack         the moving water; the website's files (webpack.py)
    python relief.py drop 3                       take job 3 out of the queue
    python relief.py start                        run the queue in the background, on its own: it outlives the terminal
    python relief.py run                          the same, here
    python relief.py log [3]                      the end of a job's log (the running one's, or the last's)

`add` puts a job last; with --first, before the others. Jobs run one after another, so there is never more than one Blender
from here (gpu.py's lock holds off the rest). A job that was running when the PC went down is run again: every step
carries on from what is on the disk.

Where things are on this PC is in relief.local.json beside this file, which git ignores:
    {"root": "the work folder", "map": "the viewer's folder", "export": "wow.export's export"}
root holds world/ (blocks), cities/, work/, notes/, cache/, pack/, and this command's queue.json and logs/."""
import argparse, hashlib, json, os, re, subprocess, sys, time
from pathlib import Path
import gpu

HERE = Path(__file__).resolve().parent
LOCAL = Path(os.environ.get("RELIEF_LOCAL") or HERE / "relief.local.json")
KINDS = ("block", "note", "city", "join", "water", "pack")
SEA, PX, SHARE = "17,43,60", "1024", "1-0-2991"            # the deep sea's colour, a tile's width, the continents' order
NEAR = 1.5                                                 # tiles round a block whose notes reach into it


def settings():
    if not LOCAL.exists():
        sys.exit(f"{LOCAL.name} is missing: see the top of relief.py")
    s = {k: Path(v) for k, v in json.loads(LOCAL.read_text(encoding="utf-8")).items()}
    missing = [k for k in ("root", "map", "export") if k not in s]
    if missing:
        sys.exit(f"{LOCAL.name} has no {', '.join(missing)}")
    return s


class Queue:
    """The jobs, in queue.json: read and written under a lock, so adding one while the runner takes the next is safe."""
    def __init__(self, root):
        self.path = root / "queue.json"; self.logs = root / "logs"; self.logs.mkdir(parents=True, exist_ok=True)

    def read(self):
        return json.loads(self.path.read_text()) if self.path.exists() else dict(next=1, jobs=[])

    def change(self, f):
        with gpu.turn(name="queue", poll=0.1):
            q = self.read(); r = f(q)
            new = self.path.with_suffix(".new"); new.write_text(json.dumps(q, indent=1)); new.replace(self.path)
            return r

    def add(self, first=False, **job):
        def f(q):
            same = next((j for j in q["jobs"] if j["state"] == "waiting" and all(j.get(k) == v for k, v in job.items())), None)
            if same:
                return same                                # (asked for twice is wanted once)
            j = dict(id=q["next"], state="waiting", added=time.time(), **job); q["next"] += 1
            waiting = [k for k, o in enumerate(q["jobs"]) if o["state"] == "waiting"]
            q["jobs"].insert(waiting[0] if first and waiting else len(q["jobs"]), j)
            return j
        return self.change(f)

    def mark(self, i, **what):
        self.change(lambda q: [j.update(what) for j in q["jobs"] if j["id"] == i])

    def take(self):
        """The next job: one left running by a runner that died comes first."""
        def f(q):
            j = next((j for j in q["jobs"] if j["state"] == "running"), None) or next((j for j in q["jobs"] if j["state"] == "waiting"), None)
            if j:
                j.update(state="running", started=time.time())
            done = [j for j in q["jobs"] if j["state"] in ("done", "failed")]
            q["jobs"] = [j for j in q["jobs"] if j not in done[:-20]]
            return dict(j) if j else None
        return self.change(f)


def pair(text):
    try:
        x, y = map(int, text.replace("_", ",").split(",")); return f"{x},{y}"
    except ValueError:
        sys.exit(f"{text}: a block is two numbers, as 15,22")


def made_from(s, block):
    """What a block's picture depends on besides the game: the look and the notes' circles that reach it, as one mark."""
    x, y = map(int, block.split(",")); h = hashlib.sha1((HERE / "preset.json").read_bytes().replace(b"\r\n", b"\n"))
    for name in ("forest.json", "reshape.json"):
        p = s["root"] / "notes" / name
        near = [c for c in (json.loads(p.read_text()) if p.exists() else []) if x - NEAR - c["r"] < c["x"] < x + 4 + NEAR + c["r"] and y - NEAR - c["r"] < c["y"] < y + 4 + NEAR + c["r"]]
        h.update(json.dumps(near, sort_keys=True).encode())
    return h.hexdigest()


def environment(s):
    notes = s["root"] / "notes"
    return dict(os.environ, RELIEF_EXPORT=s["export"].as_posix(), RELIEF_CACHE=(s.get("cache") or s["root"] / "cache").as_posix(),
                RELIEF_FOREST=(notes / "forest.json").as_posix(), RELIEF_RESHAPE=(notes / "reshape.json").as_posix(),
                RELIEF_SEA=SEA, RELIEF_DETAIL="1", RELIEF_TREES="bushes", RELIEF_FIRST="1", PYTHONUNBUFFERED="1")


def steps(s, job):
    """The commands a job runs, in order."""
    root, out, py = s["root"], s["map"], sys.executable
    world, cities = [py, "continent.py", root / "world", out / "sharp", PX], root / "cities"
    if job["kind"] == "block":
        return [world + ["--share", SHARE] + job["blocks"]]
    if job["kind"] == "join":
        seas = [] if job["blocks"] else [[py, "continent.py", root / "work", out / "deep", "512", "--cities", cities]]
        return [world + job["blocks"] + ["--relay"]] + seas
    if job["kind"] == "city":
        one = [py, "city.py", cities, out, job["name"]] + (["--px", str(job["px"])] if job.get("px") else [])
        return [one + ["--try"]] if job.get("trial") else [one, [py, "continent.py", root / "work", out / "deep", "512", "--cities", cities]]
    if job["kind"] == "water":
        return [[py, "water.py", out / "water", root / "world", root / "work"]]
    site = out.parent                                      # (public/map/, where the site's pages look)
    return [[py, "webpack.py", out, root / "pack"], [py, "webworld.py", root / "pack", out, site]]


def work(s, q, job):
    """One job, its output in logs/<id>.log. True if every step ended well."""
    env, marks = environment(s), {}
    if job["kind"] == "block":
        for b in job["blocks"]:
            marks[b] = made_from(s, b)                     # (as it is now: a note changed during the render leaves it out of date)
            laid = s["root"] / "world" / b.replace(",", "_") / "laid"
            if laid.exists() and laid.stat().st_mtime < job["added"]:
                laid.unlink()                              # (one laid since it was asked for was done before the runner stopped)
    with open(q.logs / f"{job['id']}.log", "a", encoding="utf-8") as f:
        for step in steps(s, job):
            print(time.strftime("%H:%M:%S"), "$", " ".join(map(str, step[1:])), file=f, flush=True)
            code = subprocess.run([str(a) for a in step], cwd=HERE, env=env, stdout=f, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL).returncode
            if code:
                print("ended with", code, file=f); return False
    for b, mark in marks.items():
        d = s["root"] / "world" / b.replace(",", "_")
        if not (d / "laid").exists():
            return False
        (d / "made.json").write_text(json.dumps(dict(mark=mark, at=time.strftime("%Y-%m-%d %H:%M"))))
    return True


def running():
    """Whether a runner holds its lock."""
    try:
        with gpu.turn(name="runner", wait=False):
            return False
    except BlockingIOError:
        return True


def run(s, q):
    if os.name == "nt":                                    # the PC stays awake while there is work
        import ctypes
        ctypes.windll.kernel32.SetThreadExecutionState(0x80000000 | 0x00000001)
    try:
        with gpu.turn(name="runner", wait=False):
            while job := q.take():
                t = time.time(); ok = work(s, q, job)
                q.mark(job["id"], state="done" if ok else "failed", took=round(time.time() - t))
                print(time.strftime("%H:%M:%S"), named(job), "done" if ok else f"FAILED: relief.py log {job['id']}", flush=True)
    except BlockingIOError:
        sys.exit("a runner is at work already: relief.py status")


def start(s):
    if running():
        return print("a runner is at work already; it will come to what was added")
    line = subprocess.list2cmdline([sys.executable, str(HERE / "relief.py"), "run"])
    if os.name == "nt":                                    # started by Windows itself, so that closing the terminal or the chat does not end it
        whole = f'cmd /s /c "{line} > "{s["root"] / "logs" / "runner.log"}" 2>&1"'.replace("'", "''")
        make = f"(Invoke-CimMethod Win32_Process -MethodName Create -Arguments @{{CommandLine='{whole}'; ProcessStartupInformation=(New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{{ShowWindow=[uint16]0}})}}).ReturnValue"
        r = subprocess.run(["powershell", "-NoProfile", "-Command", make], capture_output=True, text=True)
        if r.stdout.strip() != "0":
            sys.exit("could not start: " + (r.stderr or r.stdout).strip()[:300])
    else:
        subprocess.Popen([sys.executable, str(HERE / "relief.py"), "run"], start_new_session=True, stdin=subprocess.DEVNULL,
                         stdout=open(s["root"] / "logs" / "runner.log", "w"), stderr=subprocess.STDOUT)
    print("started")


def named(j):
    what = j.get("name") or " ".join(j.get("blocks") or []) or ("everything" if j["kind"] == "join" else "")
    return " ".join(filter(None, [f"{j['id']}:", j["kind"], what, "(trial)" if j.get("trial") else "", f"for note {j['note']}" if j.get("note") else ""]))


def lasting(seconds):
    return f"{seconds / 3600:.1f} h" if seconds > 5400 else f"{round(seconds / 60)} min" if seconds > 90 else f"{round(seconds)} s"


def guess(jobs, j):
    """How long a job may take: as its like did, a block at a time."""
    each = lambda o: max(1, len(o.get("blocks") or []))
    like = [o["took"] / each(o) for o in jobs if o["state"] == "done" and o["kind"] == j["kind"] and bool(o.get("trial")) == bool(j.get("trial")) and bool(o.get("blocks")) == bool(j.get("blocks"))]
    return sum(like) / len(like) * each(j) if like else None


def status(s, q):
    jobs, on = q.read()["jobs"], running(); left, unsure = 0, False
    for j in jobs:
        if j["state"] == "running":
            g = guess(jobs, j); gone = time.time() - j["started"]
            print("running" if on else "STOPPED", named(j), f"for {lasting(gone)}" + (f", about {lasting(max(60, g - gone))} left" if g and on else "") if on else "(relief.py start carries on)")
            left += max(60, g - gone) if g else 0; unsure |= not g
    for j in jobs:
        if j["state"] == "waiting":
            g = guess(jobs, j); print("waiting", named(j), f"about {lasting(g)}" if g else ""); left += g or 0; unsure |= not g
    if left:
        print("in all about", lasting(left), "and the jobs of a kind not timed yet" if unsure else "")
    if not any(j["state"] in ("running", "waiting") for j in jobs):
        print("nothing waiting")
    elif not on:
        print("no runner: relief.py start")
    for j in [j for j in jobs if j["state"] in ("done", "failed")][-5:]:
        print(j["state"].upper() if j["state"] == "failed" else j["state"], named(j), "in", lasting(j["took"]))
    dirs = [d for d in (s["root"] / "world").iterdir() if d.is_dir()]
    laid = [d for d in dirs if (d / "laid").exists()]; print(len(laid), "blocks on the map" + (f", {len(dirs) - len(laid)} not finished: " + " ".join(d.name.replace("_", ",") for d in dirs if d not in laid) if len(laid) < len(dirs) else ""))
    old = [b for d in laid if (d / "made.json").exists() for b in [d.name.replace("_", ",")] if json.loads((d / "made.json").read_text())["mark"] != made_from(s, b)]
    if old:
        print("out of date (the look or a note changed since):", " ".join(old))


def main():
    ap = argparse.ArgumentParser(prog="relief.py", description="The relief map's renders: queue, runner, status.")
    sub = ap.add_subparsers(dest="do", required=True)
    for name in ("status", "run", "start"):
        sub.add_parser(name)
    a_ = sub.add_parser("add"); a_.add_argument("kind", choices=KINDS); a_.add_argument("what", nargs="*")
    a_.add_argument("--first", action="store_true"); a_.add_argument("--try", dest="trial", action="store_true"); a_.add_argument("--px", type=int)
    sub.add_parser("drop").add_argument("id", type=int)
    sub.add_parser("log").add_argument("id", type=int, nargs="?")
    a = ap.parse_args(); s = settings(); q = Queue(s["root"])
    if a.do == "add":
        job = dict(kind=a.kind)
        if a.kind in ("block", "join"):
            job["blocks"] = [pair(b) for b in a.what]
            if a.kind == "block" and not job["blocks"]:
                ap.error("which blocks?")
        elif a.kind == "note":
            if len(a.what) != 1:
                ap.error("which note?")
            r = subprocess.run([sys.executable, "notes.py", str(s["map"] / "deep"), str(s["root"] / "notes"), "blocks", a.what[0]], cwd=HERE, capture_output=True, text=True)
            if r.returncode or not r.stdout.split():
                sys.exit(f"note {a.what[0]}: no blocks found. {r.stderr.strip()[-200:]}")
            job = dict(kind="block", blocks=r.stdout.split(), note=int(a.what[0]))
        elif a.kind == "city":
            there = re.findall(r'^    dict\(name="(\w+)"', (HERE / "city.py").read_text(encoding="utf-8"), re.M)      # (city.py itself runs when imported)
            for n in a.what or ap.error("which city?"):
                if n not in there:
                    sys.exit(f"{n}: not one of {', '.join(there)}")
            for n in a.what:
                print("added", named(q.add(a.first, **{k: v for k, v in dict(kind="city", name=n, trial=a.trial, px=a.px).items() if v})))
            return
        elif a.what:
            ap.error(f"{a.kind} takes nothing more")
        print("added", named(q.add(a.first, **job)))
    elif a.do == "drop":
        def f(jobs):
            j = next((j for j in jobs["jobs"] if j["id"] == a.id and j["state"] != "running"), None)
            if j:
                jobs["jobs"].remove(j)
            return j
        j = q.change(f); print("dropped " + named(j) if j else f"no job {a.id} that isn't running")
    elif a.do == "log":
        logs = sorted(q.logs.glob("[0-9]*.log"), key=lambda p: p.stat().st_mtime)
        p = q.logs / f"{a.id}.log" if a.id else logs[-1] if logs else None
        print("".join(p.read_text(encoding="utf-8", errors="replace").splitlines(True)[-25:]) if p and p.exists() else "no log")
    elif a.do == "status":
        status(s, q)
    elif a.do == "start":
        start(s)
    else:
        run(s, q)


if __name__ == "__main__":
    main()
