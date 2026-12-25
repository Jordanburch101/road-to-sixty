"""One Blender at a time on this PC: two at once ran it out of memory. `with gpu.turn():` round a render waits for the
others' to end. The lock is the operating system's, on a file in the temp folder, so a run that dies lets go of it.
RELIEF_FILL=1 marks a long run that only fills the time between others: it asks less often, so they go first; RELIEF_FIRST=1 one wanted
before the rest, which asks all the time. The same
lock under another name keeps two runs from laying into one picture at once. wait=False: BlockingIOError if it is taken."""
import contextlib, os, tempfile, time


@contextlib.contextmanager
def turn(poll=0, name="gpu", wait=True):
    poll = poll or (15 if os.environ.get("RELIEF_FILL") == "1" else 0.1 if os.environ.get("RELIEF_FIRST") == "1" else 3)
    # (RELIEF_SLOTS: so many at once. A cave's render is small and mostly the loading of models, and left the card idle)
    many = int(os.environ.get("RELIEF_SLOTS", "1")) if name == "gpu" and os.name == "nt" and wait else 1
    if many > 1:
        import msvcrt
        files = [open(os.path.join(tempfile.gettempdir(), f"relief-{name}{k or ''}.lock"), "a+b") for k in range(many)]
        try:
            while True:
                for f in files:
                    try:
                        f.seek(0); msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1); break
                    except OSError: continue
                else:
                    time.sleep(1); continue
                break
            yield
        finally:
            for f in files: f.close()
        return
    f = open(os.path.join(tempfile.gettempdir(), f"relief-{name}.lock"), "a+b")
    try:
        if os.name == "nt":
            import msvcrt
            while True:
                try:
                    f.seek(0); msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1); break
                except OSError:
                    if not wait: raise BlockingIOError(name) from None
                    time.sleep(poll)
        else:
            import fcntl
            fcntl.flock(f, fcntl.LOCK_EX | (0 if wait else fcntl.LOCK_NB))
        yield
    finally:
        f.close()                # closing lets go of the lock
