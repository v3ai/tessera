#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""tessera-waydroid-init against a fake waydroid package and a flaky HTTP server.

Usage: waydroid_init_test.py <tessera-waydroid-init>

The server sends a 3 MB file badly: the first connection closes after 1 MB,
the second stalls after another 0.5 MB, later ones behave. The wrapper has to
finish the file by resuming (Range), report progress line by line while it
runs, and say why when a download cannot work at all.
"""
import hashlib
import http.server
import os
import subprocess
import sys
import tempfile
import threading
import time

WRAPPER = os.path.abspath(sys.argv[1])
BLOB = bytes((i * 7 + (i >> 8)) & 0xFF for i in range(3 * 1000 * 1000))
failures = 0


def check(name, ok):
    global failures
    print(("ok " if ok else "FAIL ") + name)
    if not ok:
        failures += 1


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"
    hits = 0
    ranges = []

    def log_message(self, *args):
        pass

    def do_GET(self):
        cls = Handler
        if self.path == "/gone.zip":
            self.send_error(404)
            return
        if self.path == "/broken.zip":
            self.send_error(500)
            return
        cls.hits += 1
        hit = cls.hits
        start = 0
        rng = self.headers.get("Range")
        if rng and rng.startswith("bytes="):
            start = int(rng[6:].split("-")[0])
            cls.ranges.append(start)
            self.send_response(206)
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, len(BLOB) - 1, len(BLOB)))
        else:
            self.send_response(200)
        self.send_header("Content-Length", str(len(BLOB) - start))
        self.end_headers()
        try:
            if hit == 1:
                self.wfile.write(BLOB[start:start + 1000 * 1000])
                self.wfile.flush()
                return  # closes early
            if hit == 2:
                self.wfile.write(BLOB[start:start + 500 * 1000])
                self.wfile.flush()
                time.sleep(6)  # longer than the wrapper's stall timeout
                return
            # Slowly enough for several progress lines.
            pos = start
            while pos < len(BLOB):
                self.wfile.write(BLOB[pos:pos + 100 * 1000])
                self.wfile.flush()
                pos += 100 * 1000
                time.sleep(0.15)
        except (BrokenPipeError, ConnectionResetError):
            pass


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def main():
    server = Server(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = "http://127.0.0.1:%d" % server.server_address[1]

    with tempfile.TemporaryDirectory() as tmp:
        # A stand-in for waydroid's package: main() downloads $FAKE_URL the way
        # tools/helpers/images.py does and reports errors like tools.main().
        lib = tmp + "/lib"
        write(lib + "/tools/__init__.py", """
import os, sys, types
from tools import helpers
import tools.helpers.http
import tools.config
def main():
    args = types.SimpleNamespace(work=os.environ["FAKE_WORK"])
    print("PREINSTALLED " + ",".join(tools.config.defaults["preinstalled_images_paths"]))
    print("ARGV " + " ".join(sys.argv[1:]))
    try:
        path = helpers.http.download(args, os.environ["FAKE_URL"], "lineage-VANILLA-waydroid_arm64-system.zip", cache=False)
        print("RESULT " + str(path))
        return 0
    except Exception as e:
        print("ERROR: " + str(e))
        return 1
""")
        write(lib + "/tools/helpers/__init__.py", "")
        write(lib + "/tools/config/__init__.py",
              "defaults = {'preinstalled_images_paths': ['/etc/waydroid-extra/images', '/usr/share/waydroid-extra/images']}\n")
        write(lib + "/tools/helpers/http.py", "def download(*a, **k):\n    raise RuntimeError('the original download ran')\n")
        work = tmp + "/work"
        os.makedirs(work)

        def run(url, lib_dir=lib, path=None, flags=()):
            env = dict(os.environ, FAKE_WORK=work, FAKE_URL=url, TESSERA_WAYDROID_LIB=lib_dir,
                       TESSERA_WAYDROID_STALL="2", TESSERA_WAYDROID_ATTEMPTS="5", TESSERA_WAYDROID_BACKOFF="0.1")
            if path:
                env["PATH"] = path
            p = subprocess.Popen([sys.executable, "-u", WRAPPER, *flags, "init", "-s", "VANILLA"], env=env,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            lines = []
            first_progress = None
            started = time.monotonic()
            for line in p.stdout:
                lines.append(line.rstrip("\n"))
                if first_progress is None and line.startswith("[Downloading]"):
                    first_progress = time.monotonic() - started
            p.wait()
            return p.returncode, lines, first_progress, time.monotonic() - started

        # 1. Closed early, stalled, then fine: one complete file.
        code, lines, first_progress, took = run(base + "/system.zip")
        result = [l for l in lines if l.startswith("RESULT ")]
        check("flaky download succeeds", code == 0 and len(result) == 1)
        if result:
            with open(result[0][7:], "rb") as f:
                got = f.read()
            check("file is complete and intact", hashlib.sha256(got).digest() == hashlib.sha256(BLOB).digest())
            check("no partial file left", not os.path.exists(result[0][7:] + ".part"))
        check("resumed with Range, not from zero", Handler.ranges[:2] == [1000 * 1000, 1500 * 1000])
        check("two retries reported", sum(1 for l in lines if "retry=" in l) == 2)
        check("retry says the connection stalled", any("retry=3/5 the connection stalled" in l for l in lines))
        check("preinstalled images stay waydroid's first choice",
              "PREINSTALLED /etc/waydroid-extra/images,/usr/share/waydroid-extra/images" in lines)
        check("stage line names the image", any(l.startswith("tessera-android-setup: stage=download image=system total=3000000") for l in lines))
        progress = [l for l in lines if l.startswith("[Downloading]")]
        check("progress lines, one per line", len(progress) >= 3 and all("MB/3.00 MB" in l for l in progress))
        # Unbuffered: the first progress line arrives while the download runs, not at exit.
        check("progress arrives while downloading", first_progress is not None and first_progress < took - 0.5)

        # 2. A server error: every attempt fails, the reason is stated.
        code, lines, _, _ = run(base + "/broken.zip")
        check("server error -> failure", code == 1)
        check("detail line with the reason", any(l == "tessera-android-setup: detail=Download failed: the server answered 500" for l in lines))
        check("waydroid-style ERROR line", any(l.startswith("ERROR: Download failed") for l in lines))
        check("all attempts used", sum(1 for l in lines if "retry=" in l) == 4)

        # 3. 404 is final: no retries.
        code, lines, _, _ = run(base + "/gone.zip")
        check("404 -> failure without retries", code == 1 and not any("retry=" in l for l in lines))

        # 4. Nobody listening.
        code, lines, _, _ = run("http://127.0.0.1:9/system.zip")
        check("connection refused -> failure with reason", code == 1 and any("detail=Download failed: could not connect" in l for l in lines))

        # 5. No waydroid package at that place: plain waydroid from PATH runs.
        fake_bin = tmp + "/bin"
        write(fake_bin + "/waydroid", "#!/bin/sh\necho \"plain waydroid $* unbuffered=$PYTHONUNBUFFERED\"\nexit 7\n")
        os.chmod(fake_bin + "/waydroid", 0o755)
        code, lines, _, _ = run(base + "/system.zip", lib_dir=tmp + "/nowhere", path=fake_bin + ":" + os.environ.get("PATH", ""))
        check("fallback runs plain waydroid", code == 7 and "plain waydroid init -s VANILLA unbuffered=1" in lines)

        # 6. --download: waydroid must not see the packaged images (the Google
        #    variant next to tessera-android-images), and never gets the flag.
        code, lines, _, _ = run(base + "/system.zip", flags=("--download",))
        check("--download succeeds", code == 0 and any(l.startswith("RESULT ") for l in lines))
        check("--download hides preinstalled images", "PREINSTALLED " in lines)
        check("--download is not passed on", "ARGV init -s VANILLA" in lines)
        # Without waydroid's package the plain program would take the packaged
        # images again: that is an error, not a fallback.
        code, lines, _, _ = run(base + "/system.zip", lib_dir=tmp + "/nowhere",
                                path=fake_bin + ":" + os.environ.get("PATH", ""), flags=("--download",))
        check("--download without the package -> 4, no plain run",
              code == 4 and not any(l.startswith("plain waydroid") for l in lines)
              and any(l.startswith("tessera-android-setup: detail=") for l in lines))

    server.shutdown()
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
