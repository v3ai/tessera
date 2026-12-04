# Test client for tessera-boostd (boostd_test.sh): python3 -I boostd_client.py SOCK CGFS DEVDIR SCRIPT
# SCRIPT: ';'-separated "send <text>" | "sleep <ms>" | "print" (service floor, slice floor, GPU
# min_freq as the fake files hold them; "-" for a missing file) | "close".
import socket
import sys
import time

s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
cg, dev = sys.argv[2], sys.argv[3]


def rd(path):
    try:
        return open(path).read().strip()
    except OSError:
        return "-"


for line in sys.argv[4].split(";"):
    op, _, arg = line.partition(" ")
    if op == "send":
        s.sendall((arg + "\n").encode())
    elif op == "sleep":
        time.sleep(int(arg) / 1000)
    elif op == "print":
        print(rd(cg + "/system.slice/tinydm.service/cpu.uclamp.min"),
              rd(cg + "/system.slice/cpu.uclamp.min"),
              rd(dev + "/3d00000.gpu/min_freq"))
    elif op == "close":
        s.close()
