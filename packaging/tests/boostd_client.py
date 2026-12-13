# Test client for tessera-boostd (boostd_test.sh): python3 -I boostd_client.py SOCK CGFS DEVDIR SCRIPT
# SCRIPT: ';'-separated "send <text>" | "sleep <ms>" | "print" (session floor, slice floor, GPU
# min_freq as the fake files hold them; "-" for a missing file) | "close".
import os
import socket
import sys
import time

# What /proc/<pid>/cgroup would say, for the daemon under test (TESSERA_BOOST_PROC).
own = os.path.join(os.environ["FAKE_PROC"], str(os.getpid()))
os.makedirs(own, exist_ok=True)
with open(own + "/cgroup", "w") as f:
    f.write("0::" + os.environ["FAKE_CGROUP"] + "\n")

s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
cg, dev = sys.argv[2], sys.argv[3]


def rd(path):
    try:
        return open(path).read().strip()
    except OSError:
        return "-"


def put(data):
    try:
        s.sendall(data)
    except OSError:  # the daemon closed us (refused or dropped)
        pass


for line in sys.argv[4].split(";"):
    op, _, arg = line.partition(" ")
    if op == "send":
        put((arg + "\n").encode())
    elif op == "raw":  # bytes as given, python escapes decoded, no newline added
        put(arg.encode().decode("unicode_escape").encode("latin-1"))
    elif op == "rawA":  # <n> letters A, no newline
        put(b"A" * int(arg))
    elif op == "sleep":
        time.sleep(int(arg) / 1000)
    elif op == "print":
        print(rd(cg + "/user.slice/user-1000.slice/session-3.scope/cpu.uclamp.min"),
              rd(cg + "/user.slice/cpu.uclamp.min"),
              rd(dev + "/3d00000.gpu/min_freq"))
    elif op == "close":
        s.close()
