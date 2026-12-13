# Holds a connection to tessera-boostd and sends one verb: python3 -I boostd_hold.py SOCK VERB SECONDS [READYFILE]
# (boostd_test.sh kills the daemon while this client is connected).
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
s.sendall((sys.argv[2] + "\n").encode())
if len(sys.argv) > 4:
    open(sys.argv[4], "w").close()  # connected and sent: the test may go on
time.sleep(float(sys.argv[3]))
