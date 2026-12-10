"""Live preview of the addon's UI in a browser.

Run from the repository root:  python3 tools/preview/server.py  [port]
then open http://127.0.0.1:8765. The page redraws whenever a .lua file changes, and
replays every click and text entry made in it (Reset clears them).
"""

import glob
import json
import os
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.getcwd()
HERE = os.path.dirname(os.path.abspath(__file__))
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
WATCHED = ["ForeverOrderSystem/*.lua", "tools/preview/*.lua"]

lock = threading.Lock()
actions = []
cache = {"key": None, "body": None, "version": 0}


def sources_key():
    stamps = []
    for pattern in WATCHED:
        for path in sorted(glob.glob(os.path.join(ROOT, pattern))):
            stamps.append((path, os.path.getmtime(path)))
    return (tuple(stamps), tuple(actions))


def render():
    with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as fh:
        fh.write("\n".join(actions) + "\n")
        replay = fh.name
    try:
        run = subprocess.run(
            ["luajit", "tools/preview/preview.lua", replay],
            cwd=ROOT, capture_output=True, text=True, timeout=20,
        )
    finally:
        os.unlink(replay)
    if run.returncode != 0:
        return {"error": (run.stderr or run.stdout).strip()[-4000:]}
    try:
        return json.loads(run.stdout)
    except ValueError as err:
        return {"error": "bad output: %s\n%s" % (err, run.stdout[:2000])}


def state():
    with lock:
        key = sources_key()
        if key != cache["key"]:
            data = render()
            cache["version"] += 1
            data["version"] = cache["version"]
            data["actions"] = len(actions)
            cache["key"], cache["body"] = key, json.dumps(data, ensure_ascii=False).encode("utf-8")
        return cache["body"]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, code, body, kind):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/state"):
            self.send(200, state(), "application/json; charset=utf-8")
        elif self.path in ("/", "/index.html"):
            with open(os.path.join(HERE, "index.html"), "rb") as fh:
                self.send(200, fh.read(), "text/html; charset=utf-8")
        else:
            self.send(404, b"not found", "text/plain")

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        payload = json.loads(self.rfile.read(length) or b"{}")
        with lock:
            if self.path == "/reset":
                actions.clear()
            elif self.path == "/undo":
                if actions:
                    actions.pop()
            elif self.path == "/action":
                kind, wid = payload.get("kind"), int(payload.get("id", 0))
                value = str(payload.get("value", "")).replace("\n", " ")
                if kind in ("click", "enter"):
                    actions.append("%s %d" % (kind, wid))
                elif kind == "text":
                    # consecutive typing into one box is one step
                    prefix = "text %d " % wid
                    if actions and actions[-1].startswith(prefix):
                        actions.pop()
                    actions.append(prefix + value)
                elif kind == "wheel":
                    actions.append("wheel %d %d" % (wid, int(payload.get("value", 0))))
        self.send(200, state(), "application/json; charset=utf-8")


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    print("preview on http://127.0.0.1:%d" % PORT, flush=True)
    server.serve_forever()
