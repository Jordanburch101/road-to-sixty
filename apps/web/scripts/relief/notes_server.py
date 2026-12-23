"""Serves a continent render's tile pyramid (continent.py's out folder, with viewer.html as index.html) and keeps the
notes painted on it (notes.json): GET /notes.json reads them, POST /notes.json writes them all at once. Listens on this
machine only (127.0.0.1); the notes and their pictures are local, never published.
Usage: python notes_server.py out_folder notes_folder [port]   (default port 8765; then open http://127.0.0.1:8765/)"""
import json, os, sys, tempfile
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

out, notes_dir = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
port = int(sys.argv[3]) if len(sys.argv) > 3 else 8765
notes_dir.mkdir(parents=True, exist_ok=True)
NOTES = notes_dir / "notes.json"


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")         # tiles change as blocks are rendered again
        super().end_headers()

    def translate_path(self, path):
        # the notes' pictures (before and after crops) live with the notes, outside the tiles
        if path.split("?")[0].startswith("/shots/"):
            return str(notes_dir / path.split("?")[0].lstrip("/"))
        return super().translate_path(path)

    def do_GET(self):
        if self.path.split("?")[0] == "/notes.json":
            body = NOTES.read_bytes() if NOTES.exists() else b'{"notes": []}'
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().do_GET()

    def do_POST(self):
        if self.path.split("?")[0] != "/notes.json":
            self.send_error(404)
            return
        n = int(self.headers.get("Content-Length", 0))
        try:
            data = json.loads(self.rfile.read(n))
            assert isinstance(data.get("notes"), list)
        except Exception:
            self.send_error(400, "not notes")
            return
        # written whole, through a temporary file, so a half-written file never replaces good notes
        fd, tmp = tempfile.mkstemp(dir=notes_dir, suffix=".tmp")
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=1)
        os.replace(tmp, NOTES)
        self.send_response(204)
        self.end_headers()

    def log_message(self, *a):
        pass


print(f"notes server: http://127.0.0.1:{port}/  tiles {out}  notes {NOTES}", flush=True)
ThreadingHTTPServer.request_queue_size = 256     # a view of the map asks for a hundred files at once; past five waiting, they were refused
ThreadingHTTPServer(("127.0.0.1", port), partial(Handler, directory=str(out))).serve_forever()
