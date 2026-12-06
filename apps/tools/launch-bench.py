#!/usr/bin/env python3
"""Launch latency of Tessera apps inside the nested compositor, as the shell measures it.

  apps/tools/launch-bench.py [apps...] [--runs N] [--prewarm 0|1|both] [--cpus LIST] [--quota PCT]
                             [--check baseline.json] [--json]

Starts the shell headless (offscreen QPA; the apps render with the software renderer), launches
every app through AppModel.launch(), closes it again, and reads the shell's own trace:

  tessera: launch <id> pid <pid>[ (prewarmed host)]: ...
  tessera: window <n> of pid <pid>: toplevel after <ms> ms, first frame after <ms> ms
  tessera: launch of pid <pid> took <ms> ms on the shell's GUI thread (debug, tessera.launch)

Per app it prints the best and the median of N runs for "exec" (the app is exec'd from its
.desktop Exec line) and "host" (the shell's prewarmed tessera-apphost becomes the app), and
the ratio. The best of N is the number to compare: it is what a quiet machine does. "shell" is
the median time the launch call itself held the shell's GUI thread (environment, fork + exec or
the hand-over to the host), exec / host.

  --cpus 0        pin the shell and the apps to these CPUs (taskset), e.g. one core
  --quota 25      run everything in a transient systemd scope with CPUQuota=25%: with --cpus 0
                  this is a rough stand-in for one core of the phone (4-6x slower)
  --check FILE    compare with a baseline {"ratioMax": 0.75, "apps": [...]}. Exit 1 when an app
                  never started from the prewarmed host (two more rounds are tried first).
                  A host launch that is not at least ratioMax faster than exec is reported
                  as a warning: wall-clock numbers on a shared machine are no reason to fail
                  a test run. --strict makes that an error too (quiet machine, release checks).

BUILD=<dir> selects the build tree (default: build).
"""
import argparse
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILD = os.environ.get("BUILD", os.path.join(ROOT, "build"))
DEFAULT_APPS = ["messages", "phone", "contacts", "settings", "photos", "notes", "music", "clock",
                "calculator", "files", "weather", "reminders", "calendar"]

LAUNCH = re.compile(r"tessera: launch (\S+) pid (\d+)( \(prewarmed host\))?:")
SPAWN = re.compile(r"tessera: launch of pid (\d+) took ([0-9.]+) ms")
FRAME = re.compile(r"tessera: window \d+ of pid (\d+): toplevel after (\d+) ms, first frame after (\d+) ms")


def desktop_id(app):
    exe = os.path.join(BUILD, "bin", "tessera-app-" + app)
    ddir = os.path.join(BUILD, "share", "applications")
    for name in sorted(os.listdir(ddir)):
        with open(os.path.join(ddir, name), encoding="utf-8") as f:
            for line in f:
                if line.startswith("Exec=") and line[5:].split()[0] == exe:
                    return name[:-len(".desktop")]
    sys.exit("launch-bench: no .desktop for %s in %s (build first)" % (app, ddir))


def run_shell(apps, prewarm, args, scale):
    """One shell session launching every app once. Returns {app: (toplevel, frame, hosted)}."""
    ids = {a: desktop_id(a) for a in apps}
    step = int(args.step * scale)
    evals = []
    t = int(1500 * scale) + (step if prewarm else 0)
    for a in apps:
        evals.append("%d:AppModel.launch('%s')" % (t, ids[a]))
        # Close it again: the next launch starts from the home screen, like a tap on an icon.
        evals.append("%d:AppWindowModel.closeAll()" % (t + step * 2 // 3))
        t += step
    env = dict(os.environ)
    for k in ("WAYLAND_DISPLAY", "QT_SCALE_FACTOR", "DISPLAY"):
        env.pop(k, None)
    runtime = tempfile.mkdtemp(prefix="tessera-launch-")
    os.chmod(runtime, 0o700)
    env.update(
        XDG_RUNTIME_DIR=runtime, XDG_CONFIG_HOME=os.path.join(runtime, "config"),
        XDG_DATA_HOME=os.path.join(runtime, "data"), XDG_CACHE_HOME=os.path.join(runtime, "cache"),
        QT_QPA_PLATFORM="offscreen", TESSERA_MOCK="1", TESSERA_EPHEMERAL="1",
        TESSERA_FAKE_TIME="2026-06-01T10:30:00", TESSERA_APPLICATIONS_DIRS=os.path.join(BUILD, "share", "applications"),
        TESSERA_QML_DIR=os.path.join(BUILD, "qml"), TESSERA_APP_SOFTWARE="1",
        TESSERA_APP_PREWARM="1" if prewarm else "0", TESSERA_APP_PREWARM_DELAY_MS=str(int(300 * scale)),
        TESSERA_REAP_GRACE_MS="200", QT_LOGGING_RULES="tessera.launch.debug=true", TESSERA_EVAL="|".join(evals), TESSERA_TEST_TIMEOUT_SCALE="1")
    shot = os.path.join(runtime, "end.png")
    cmd = [os.path.join(BUILD, "bin", "tessera"), "--mock", "--unlocked", "--socket", "tessera-launch-%d" % os.getpid(),
           "--screenshot", shot, "--screenshot-delay", str(t + step), "--quit-after-screenshot"]
    if args.cpus:
        cmd = ["taskset", "-c", args.cpus] + cmd
    if args.quota:
        # systemd-run talks to the user manager through the real runtime directory; the shell
        # inside the scope gets the private one.
        cmd = ["systemd-run", "--user", "--scope", "-q", "-p", "CPUQuota=%d%%" % args.quota, "--",
               "env", "XDG_RUNTIME_DIR=" + runtime] + cmd
        for k in ("XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS"):
            if k in os.environ:
                env[k] = os.environ[k]
            else:
                env.pop(k, None)
    try:
        out = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                             timeout=120 + (t + step) / 1000 * 3).stdout
    except subprocess.TimeoutExpired as e:
        out = e.stdout.decode() if isinstance(e.stdout, bytes) else (e.stdout or "")
    finally:
        shutil.rmtree(runtime, ignore_errors=True)
    if args.verbose:
        sys.stderr.write(out)
    by_id = {v: k for k, v in ids.items()}
    pids = {}
    spawn = {}
    result = {}
    for line in out.splitlines():
        m = LAUNCH.search(line)
        if m and m.group(1) in by_id:
            pids[m.group(2)] = (by_id[m.group(1)], bool(m.group(3)))
            continue
        m = SPAWN.search(line)
        if m:
            spawn[m.group(1)] = float(m.group(2))
            continue
        m = FRAME.search(line)
        if m and m.group(1) in pids:
            app, hosted = pids.pop(m.group(1))
            result.setdefault(app, (int(m.group(2)), int(m.group(3)), hosted, spawn.get(m.group(1))))
    return result


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("apps", nargs="*")
    p.add_argument("--runs", type=int, default=3)
    p.add_argument("--prewarm", default="both", choices=["0", "1", "both"])
    p.add_argument("--cpus", default="")
    p.add_argument("--quota", type=int, default=0)
    p.add_argument("--step", type=int, default=2400, help="ms between launches (default 2400)")
    p.add_argument("--check", default="")
    p.add_argument("--strict", action="store_true")
    p.add_argument("--json", action="store_true")
    p.add_argument("--verbose", action="store_true")
    args = p.parse_args()
    baseline = {}
    if args.check:
        with open(args.check, encoding="utf-8") as f:
            baseline = json.load(f)
    apps = args.apps or baseline.get("apps") or DEFAULT_APPS
    scale = max(1, int(os.environ.get("TESSERA_TEST_TIMEOUT_SCALE", "1") or 1))
    if args.quota:
        scale *= max(1, round(100 / args.quota / 2))
    modes = {"0": [False], "1": [True], "both": [False, True]}[args.prewarm]
    samples = {a: {False: [], True: []} for a in apps}
    spawns = {a: {False: [], True: []} for a in apps}

    def add(results):
        for app, (_top, frame, hosted, shell) in results.items():
            samples[app][hosted].append(frame)
            if shell is not None:
                spawns[app][hosted].append(shell)
    # A check on an emulated host only shows that the path works: one round is enough.
    runs = 1 if args.check and scale > 1 else args.runs
    for _ in range(runs):
        for mode in modes:
            add(run_shell(apps, mode, args, scale))
    # A check must not fail because one launch came before the host was warm (loaded machine).
    for _ in range(2 if args.check and True in modes and scale == 1 else 0):
        missing = [a for a in apps if not samples[a][True]]
        if not missing:
            break
        add(run_shell(missing, True, args, scale * 2))
    rows = []
    for a in apps:
        row = {"app": a}
        for hosted, key in ((False, "exec"), (True, "host")):
            v = samples[a][hosted]
            if v:
                row[key + "BestMs"] = min(v)
                row[key + "MedianMs"] = int(statistics.median(v))
                row[key + "Runs"] = len(v)
            if spawns[a][hosted]:
                row[key + "ShellMs"] = round(statistics.median(spawns[a][hosted]), 2)
        if "execBestMs" in row and "hostBestMs" in row:
            row["ratio"] = round(row["hostBestMs"] / max(1, row["execBestMs"]), 2)
        rows.append(row)
    if args.json:
        print(json.dumps(rows, indent=1))
    else:
        print("%-12s %14s %14s %7s %15s" % ("app", "exec best/med", "host best/med", "ratio", "shell exec/host"))
        for r in rows:
            fmt = lambda k: "%5s /%5s" % (r.get(k + "BestMs", "-"), r.get(k + "MedianMs", "-"))
            shell = "%6s /%6s" % (r.get("execShellMs", "-"), r.get("hostShellMs", "-"))
            print("%-12s %14s %14s %7s %15s" % (r["app"], fmt("exec"), fmt("host"), r.get("ratio", "-"), shell))
    if not args.check:
        return 0
    if scale > 1:
        # Emulated or otherwise slow hosts (TESSERA_TEST_TIMEOUT_SCALE): wall-clock comparisons
        # say nothing there, and a host may not be warm by the time of the launch. The hand-over
        # itself is covered by core.tst_prewarm and kit.tst_apphost.
        print("launch-bench: timeout scale %d, numbers are informational" % scale)
        return 0
    limit = float(baseline.get("ratioMax", 0.85))
    failed = []
    slow = []
    for r in rows:
        if "hostBestMs" not in r:
            failed.append("%s: never started from the prewarmed host" % r["app"])
        elif "ratio" not in r:
            slow.append("%s: no exec launch measured" % r["app"])
        elif r["ratio"] > limit:
            slow.append("%s: host launch is %.2fx of exec (limit %.2f)" % (r["app"], r["ratio"], limit))
    for f in failed:
        print("launch-bench: " + f, file=sys.stderr)
    for f in slow:
        print("launch-bench: %s%s" % ("" if args.strict else "note (not failing): ", f), file=sys.stderr)
    return 1 if failed or (args.strict and slow) else 0


if __name__ == "__main__":
    sys.exit(main())
