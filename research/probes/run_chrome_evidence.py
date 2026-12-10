#!/usr/bin/env python3
"""Serve a synthetic Chrome fixture on loopback and launch its signed research probe."""

import argparse
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import threading
import time
import uuid


PROBES = Path(__file__).resolve().parent
ROOT = PROBES.parents[1]
RESULTS = ROOT / "local-results/p0-05"
PROBE = ROOT / "local-results/p0-01/CaptureProbe.app"


class ChromeFixtureServer(HTTPServer):
    def __init__(self, directory):
        self.directory = directory
        self.token = uuid.uuid4().hex
        self.page_path = f"/snaprill-{self.token}"
        self.page = (PROBES / "chrome-evidence-fixture.html").read_text().replace("__FIXTURE_TOKEN__", self.token).encode()
        super().__init__(("127.0.0.1", 0), ChromeFixtureHandler)


class ChromeFixtureHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != self.server.page_path:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.wfile.write(self.server.page)

    def do_POST(self):
        if self.path != f"{self.server.page_path}/state":
            self.send_error(404)
            return
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 512:
                raise ValueError("Invalid fixture state size")
            state = json.loads(self.rfile.read(size))
            keys = {"offset", "first", "last", "oldest", "reflows", "wheelEvents", "viewport", "ready"}
            if set(state) != keys or any(type(state[key]) is not int for key in keys - {"ready"}) or state["ready"] is not True:
                raise ValueError("Invalid fixture state")
        except (ValueError, TypeError, UnicodeDecodeError):
            self.send_error(400)
            return
        data = json.dumps(state) + "\n"
        temporary = self.server.directory / "state.tmp"
        temporary.write_text(data)
        temporary.replace(self.server.directory / "state.json")
        with (self.server.directory / "page-events.jsonl").open("a") as logfile:
            logfile.write(data)
        self.send_response(204)
        self.end_headers()

    def log_message(self, format, *args):
        return


def run(app, directory, server):
    url = f"http://127.0.0.1:{server.server_port}{server.page_path}"
    config = {"appPath": str(app), "token": server.token, "url": url}
    (directory / "chrome-config.json").write_text(json.dumps(config) + "\n")
    log = directory / "probe.log"
    subprocess.run(["/usr/bin/open", "-g", "-n", "--stdout", str(log), "--stderr", str(directory / "probe.stderr"),
                    str(PROBE), "--args", "--chrome-evidence", str(directory)], check=True)
    stop_time = time.monotonic() + 40
    while time.monotonic() < stop_time:
        lines = log.read_text() if log.is_file() else ""
        if re.search(r"^(chrome_trial=|failure=)", lines, re.MULTILINE):
            print(lines, end="")
            return 0 if "chrome_trial=passed" in lines else 1
        time.sleep(0.2)
    print(log.read_text() if log.is_file() else "Chrome probe did not produce a log.")
    return 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--chrome-app", type=Path, required=True)
    app = parser.parse_args().chrome_app.resolve()
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if info.get("CFBundleIdentifier") != "com.google.Chrome":
        parser.error("Expected the native com.google.Chrome app bundle")
    RESULTS.mkdir(parents=True, exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix="chrome-", dir=RESULTS))
    print(f"run_directory={directory}", flush=True)
    with ChromeFixtureServer(directory) as server:
        worker = threading.Thread(target=server.serve_forever)
        worker.start()
        try:
            return run(app, directory, server)
        finally:
            server.shutdown()
            worker.join()


if __name__ == "__main__":
    raise SystemExit(main())
